<#
Parsers for the metadata files emulators keep next to installed games. Each returns a hashtable,
or `$null when the file isn't in the expected format.
#>

<#
Parse a PS3 / PS Vita PARAM.SFO file into a hashtable of key -> value.
Format: https://www.psdevwiki.com/ps3/PARAM.SFO
#>
function ConvertFrom-ParamSfo {
    param (
        [Parameter(Mandatory)][byte[]]$Data
    )

    # Magic "\0PSF"
    if (($Data.Length -lt 0x14) -or ([BitConverter]::ToUInt32($Data, 0) -ne 0x46535000)) {
        $__logger.Warn("Not a PARAM.SFO file")
        return $null
    }

    [int]$keyTableStart = [BitConverter]::ToUInt32($Data, 0x08)
    [int]$dataTableStart = [BitConverter]::ToUInt32($Data, 0x0C)
    [int]$entryCount = [BitConverter]::ToUInt32($Data, 0x10)

    $params = @{}
    for ($i = 0; $i -lt $entryCount; $i++) {
        [int]$entry = 0x14 + (16 * $i)
        [int]$keyStart = $keyTableStart + [BitConverter]::ToUInt16($Data, $entry)
        [int]$dataFormat = [BitConverter]::ToUInt16($Data, $entry + 0x02)
        [int]$dataLength = [BitConverter]::ToUInt32($Data, $entry + 0x04)
        [int]$dataStart = $dataTableStart + [BitConverter]::ToUInt32($Data, $entry + 0x0C)

        [int]$keyEnd = [Array]::IndexOf($Data, [byte]0, $keyStart)
        $key = [Text.Encoding]::UTF8.GetString($Data, $keyStart, $keyEnd - $keyStart)

        if (($dataFormat -eq 0x0004) -or ($dataFormat -eq 0x0204)) {
            # UTF-8 (special mode) / UTF-8, null terminated
            $value = [Text.Encoding]::UTF8.GetString($Data, $dataStart, $dataLength).Trim("`0")
        }
        elseif ($dataFormat -eq 0x0404) {
            $value = [BitConverter]::ToInt32($Data, $dataStart)
        }
        else {
            $__logger.Warn("Unsupported PARAM.SFO data format $($dataFormat) for key $($key)")
            $value = $null
        }

        $params[$key] = $value
    }

    $__logger.Trace("ConvertFrom-ParamSfo - TITLE_ID=$($params.TITLE_ID), TITLE=$($params.TITLE), CATEGORY=$($params.CATEGORY)")
    return $params
}

<#
Parse a Wii U title's meta/meta.xml into a hashtable with TitleId, Title, Region and ProductCode.
#>
function ConvertFrom-CemuMetaXml {
    param (
        [Parameter(Mandatory)][string]$Path
    )

    $xml = New-Object System.Xml.XmlDocument
    $xml.Load($Path)
    $root = $xml.DocumentElement

    # Prefer the English long name, then the English short name, then any other non-empty long name.
    $nameNodes = @($root.SelectSingleNode('longname_en'), $root.SelectSingleNode('shortname_en')) +
        @($root.SelectNodes("*[starts-with(local-name(), 'longname_')]"))
    $title = $nameNodes | Where-Object { $_ -and (-not [string]::IsNullOrWhiteSpace($_.InnerText)) } |
        Select-Object -First 1 | ForEach-Object { $_.InnerText }

    $titleId = Get-XmlChildText $root 'title_id'
    $regionText = Get-XmlChildText $root 'region'
    $region = $null
    if ($regionText -match '^[0-9A-Fa-f]{1,8}$') {
        $region = [Convert]::ToUInt32($regionText, 16)
    }

    $meta = @{
        TitleId     = $(if ($titleId) { $titleId.ToUpperInvariant() } else { $null })
        Title       = $title
        Region      = $region
        ProductCode = (Get-XmlChildText $root 'product_code')
    }

    $__logger.Trace("ConvertFrom-CemuMetaXml - TitleId=$($meta.TitleId), Title=$($meta.Title), Region=$($meta.Region)")
    return $meta
}

function Get-XmlChildText {
    param (
        [Parameter(Mandatory, Position = 0)][System.Xml.XmlNode]$Node,
        [Parameter(Mandatory, Position = 1)][string]$Name
    )

    $child = $Node.SelectSingleNode($Name)
    if ($child) {
        return $child.InnerText.Trim()
    }
    return $null
}

<#
Parse a Wii title metadata file (content/title.tmd) into a hashtable with TitleId (16 hex digits),
Region (TMD region code) and Contents (@{ Id; Index; Type } per content).
Layout: Dolphin's TMDHeader / Content structs (Source/Core/Core/IOS/ES/Formats.h).
#>
function ConvertFrom-WiiTmd {
    param (
        [Parameter(Mandatory)][byte[]]$Data
    )

    # RSA-2048 signed TMDs only (signature type 0x00010001); the header is 0x1E4 bytes.
    if (($Data.Length -lt 0x1E4) -or ((Get-UInt32BE $Data 0) -ne 0x00010001)) {
        $__logger.Warn("Not a Wii TMD file")
        return $null
    }

    $contentCount = Get-UInt16BE $Data 0x1DE
    $contents = @()
    for ($i = 0; $i -lt $contentCount; $i++) {
        $entry = 0x1E4 + (0x24 * $i)
        if (($entry + 0x24) -gt $Data.Length) {
            break
        }
        $contents += @{
            Id    = Get-UInt32BE $Data $entry
            Index = Get-UInt16BE $Data ($entry + 0x04)
            Type  = Get-UInt16BE $Data ($entry + 0x06)
        }
    }

    $tmd = @{
        TitleId  = '{0:X8}{1:X8}' -f (Get-UInt32BE $Data 0x18C), (Get-UInt32BE $Data 0x190)
        Region   = Get-UInt16BE $Data 0x19C
        Contents = $contents
    }

    $__logger.Trace("ConvertFrom-WiiTmd - TitleId=$($tmd.TitleId), Region=$($tmd.Region), Contents=$($contents.Count)")
    return $tmd
}

<#
Read a Wii channel's name from the IMET banner header at the start of its first content (index 0).
Names are 10 languages x 42 UTF-16BE characters, starting 0x1C after the "IMET" magic
(see Dolphin's VolumeWAD::GetLongNames / Volume::ReadWiiNames). English is preferred.
#>
function Get-WiiBannerName {
    param (
        [Parameter(Mandatory)][string]$Path
    )

    $data = Read-FileHead $Path 0x400

    # The IMET header follows a short padding/build-info block (0x40 bytes on the NAND, 0x80 in a WAD footer).
    $imet = -1
    for ($offset = 0; $offset -le 0x100; $offset += 4) {
        if (($offset + 4 -le $data.Length) -and ([Text.Encoding]::ASCII.GetString($data, $offset, 4) -eq 'IMET')) {
            $imet = $offset
            break
        }
    }
    if ($imet -lt 0) {
        $__logger.Warn("No IMET banner header in $($Path)")
        return $null
    }

    $namesStart = $imet + 0x1C
    $nameBytes = 42 * 2
    foreach ($language in @(1, 0, 2, 3, 4, 5, 6, 7, 8, 9)) {
        $name = Get-Utf16BEString $data ($namesStart + ($language * $nameBytes)) $nameBytes
        if ($name) {
            $__logger.Trace("Get-WiiBannerName - language=$($language), name=$($name)")
            return $name
        }
    }
    return $null
}

<#
Parse the header of an Xbox 360 content package (STFS/SVOD "CON ", "LIVE" or "PIRS") into a hashtable
with ContentType, TitleId (8 hex digits), DisplayName and TitleName.
Layout: Xenia's XContentHeader (0x344 bytes) followed by XContentMetadata
(src/xenia/kernel/xam/xcontent/xcontent.h).
#>
function ConvertFrom-XContentHeader {
    param (
        [Parameter(Mandatory)][string]$Path
    )

    # Header and metadata up to the end of the title name (0x1691 + 0x80).
    $data = Read-FileHead $Path 0x1711
    if ($data.Length -lt 0x1711) {
        return $null
    }

    $magic = [Text.Encoding]::ASCII.GetString($data, 0, 4)
    if (@('CON ', 'LIVE', 'PIRS') -cnotcontains $magic) {
        return $null
    }

    $package = @{
        Path        = $Path
        ContentType = Get-UInt32BE $data 0x344
        TitleId     = '{0:X8}' -f (Get-UInt32BE $data 0x360)
        DisplayName = Get-Utf16BEString $data 0x411 0x100   # first of 9 languages: English
        TitleName   = Get-Utf16BEString $data 0x1691 0x80
    }

    $__logger.Trace("ConvertFrom-XContentHeader - TitleId=$($package.TitleId), ContentType=$('{0:X8}' -f $package.ContentType), DisplayName=$($package.DisplayName)")
    return $package
}

<#
Byte helpers for big-endian formats.
#>
function Get-UInt32BE {
    param ([byte[]]$Data, [int]$Offset)
    return [uint32](([int64]$Data[$Offset] -shl 24) -bor ([int64]$Data[$Offset + 1] -shl 16) -bor ([int64]$Data[$Offset + 2] -shl 8) -bor [int64]$Data[$Offset + 3])
}

function Get-UInt16BE {
    param ([byte[]]$Data, [int]$Offset)
    return [uint16](([int]$Data[$Offset] -shl 8) -bor [int]$Data[$Offset + 1])
}

<#
Decode a fixed-size, null-padded UTF-16BE string field.
#>
function Get-Utf16BEString {
    param ([byte[]]$Data, [int]$Offset, [int]$Length)

    if ($Offset + $Length -gt $Data.Length) {
        return $null
    }
    $text = [Text.Encoding]::BigEndianUnicode.GetString($Data, $Offset, $Length)
    $end = $text.IndexOf([char]0)
    if ($end -ge 0) {
        $text = $text.Substring(0, $end)
    }
    $text = $text.Trim()
    if ($text) { return $text }
    return $null
}

<#
Read at most the first Count bytes of a file (game content files can be gigabytes).
#>
function Read-FileHead {
    param (
        [Parameter(Mandatory, Position = 0)][string]$Path,
        [Parameter(Mandatory, Position = 1)][int]$Count
    )

    $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
    try {
        $buffer = New-Object byte[] ([Math]::Min([int64]$Count, $stream.Length))
        $read = 0
        while ($read -lt $buffer.Length) {
            $n = $stream.Read($buffer, $read, $buffer.Length - $read)
            if ($n -le 0) { break }
            $read += $n
        }
        return , $buffer
    }
    finally {
        $stream.Dispose()
    }
}
