<#
Emulator-independent import logic. Everything that differs between emulators lives in
emulator-definitions.ps1; this file only drives the import and talks to the Playnite database.
#>

# Playnite's built-in region IDs, used when a region has to be created.
$script:RegionSpecIds = @{
    'World'     = 'world'
    'USA'       = 'usa'
    'Europe'    = 'europe'
    'Japan'     = 'japan'
    'Asia'      = 'asia'
    'Hong Kong' = 'hongKong'
    'Korea'     = 'korea'
    'Australia' = 'australia'
    'China'     = 'china'
}

<#
Import all games installed to an emulator's virtual file system.
#>
function Import-VFSGames {
    param (
        [Parameter(Mandatory)][string]$EmulatorId
    )

    $definition = $script:EmulatorDefinitions[$EmulatorId]

    try {
        $emulator = Get-Emulator $EmulatorId $definition.DisplayName
        $platform = Get-Platform $definition

        $searchPath = & $definition.GetSearchPath $emulator
        $__logger.Trace("Import-VFSGames - searchPath=$($searchPath)")
        if (-not (Test-Path -LiteralPath $searchPath -PathType Container)) {
            throw "Invalid search path: $searchPath"
        }

        $gameDirs = @(Get-ChildItem -LiteralPath $searchPath -Directory | Where-Object { $_.Name -cmatch $definition.GameDirPattern })
        $__logger.Info("Found $($gameDirs.Count) game installations")

        $existingGames = Get-ExistingGameIndex
        $addedCount = 0

        foreach ($gameDir in $gameDirs) {
            # One unreadable game shouldn't stop the rest from importing.
            try {
                $gameInfo = & $definition.GetGameInfo $gameDir.FullName
                if ((-not $gameInfo) -or (-not $gameInfo.IsValid)) {
                    $label = $gameDir.FullName
                    if ($gameInfo -and $gameInfo.Name) {
                        $label = "$($gameInfo.Name) [$($gameDir.FullName)]"
                    }
                    $__logger.Info("Skipped game: $($label) (not a valid game installation)")
                    continue
                }

                $gameName = Format-GameName $gameInfo.Name
                if (-not $gameName) {
                    $gameName = $gameInfo.GameId
                }

                if (Test-IsDuplicateGame $existingGames $gameInfo.GameId) {
                    $__logger.Info("Skipped game: $($gameName) (already in library)")
                    continue
                }

                $game = New-EmulatedGame -Emulator $emulator -Platform $platform -GameId $gameInfo.GameId -Name $gameName `
                    -RegionName $gameInfo.RegionName -InstallDirectory $gameDir.FullName `
                    -Arguments (& $definition.GetArguments $gameInfo.GameId)

                $PlayniteApi.Database.Games.Add($game)
                [void]$existingGames.GameIds.Add($game.GameId)
                $addedCount++
                $__logger.Info("Added game: $($gameName)")
            }
            catch {
                $__logger.Warn("Skipped game: $($gameDir.FullName) ($($_.Exception.Message))")
            }
        }

        $__logger.Info("Added $($addedCount) game(s)")
    }
    catch {
        $__logger.Error("Importing $($definition.DisplayName) games failed: $($_.Exception.Message)")
        $PlayniteApi.Dialogs.ShowErrorMessage($_.Exception.Message, "Import Emulator VFS Games")
    }
}

<#
Get the first emulator configured in Playnite with the given built-in emulator ID.
#>
function Get-Emulator {
    param (
        [Parameter(Mandatory, Position = 0)][string]$EmulatorId,
        [Parameter(Mandatory, Position = 1)][string]$DisplayName
    )

    $emulator = $PlayniteApi.Database.Emulators | Where-Object { $_.BuiltInConfigId -eq $EmulatorId } | Select-Object -First 1
    if (-not $emulator) {
        throw "Unable to locate $DisplayName. Add it to Playnite's emulator configuration first."
    }

    $__logger.Trace("Get-Emulator - emulator=$($emulator.Name), installDir=$($emulator.InstallDir)")
    return $emulator
}

<#
Find the Playnite platform for an emulator definition, by built-in platform ID first and then by name,
so a renamed platform is still found.
#>
function Get-Platform {
    param (
        [Parameter(Mandatory)][hashtable]$Definition
    )

    $platform = $PlayniteApi.Database.Platforms | Where-Object { $_.SpecificationId -eq $Definition.PlatformSpecId } | Select-Object -First 1
    if (-not $platform) {
        $platform = $PlayniteApi.Database.Platforms | Where-Object { $_.Name -eq $Definition.PlatformName } | Select-Object -First 1
    }
    if (-not $platform) {
        $__logger.Warn("Platform not found: $($Definition.PlatformName). Games will be imported without a platform.")
    }

    $__logger.Trace("Get-Platform - platform=$($platform)")
    return $platform
}

<#
Get the ID of a Playnite region by name, creating the region if it doesn't exist yet.
#>
function Get-RegionId {
    param (
        [string]$RegionName
    )

    if (-not $RegionName) {
        return $null
    }

    $specId = $script:RegionSpecIds[$RegionName]
    if (-not $specId) {
        $specId = $RegionName.ToLowerInvariant()
    }

    $region = $PlayniteApi.Database.Regions | Where-Object { ($_.SpecificationId -eq $specId) -or ($_.Name -eq $RegionName) } | Select-Object -First 1
    if (-not $region) {
        $region = New-Object 'Playnite.SDK.Models.Region'
        $region.Name = $RegionName
        $region.SpecificationId = $specId
        $PlayniteApi.Database.Regions.Add($region)
        $__logger.Info("Added region: $($RegionName)")
    }

    return $region.Id
}

<#
Collect the game IDs and play action arguments already in the library, so duplicate checks don't
re-scan the whole database for every game.
#>
function Get-ExistingGameIndex {
    $index = @{
        GameIds   = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        Arguments = [System.Collections.Generic.List[string]]::new()
    }

    foreach ($game in $PlayniteApi.Database.Games) {
        if ($game.GameId) {
            [void]$index.GameIds.Add($game.GameId)
        }
        if ($game.GameActions) {
            foreach ($action in $game.GameActions) {
                if ($action.Arguments) {
                    $index.Arguments.Add($action.Arguments)
                }
            }
        }
    }

    return $index
}

<#
A game is a duplicate if its game ID is already in the library, or if any game action's arguments contain it.
#>
function Test-IsDuplicateGame {
    param (
        [Parameter(Mandatory, Position = 0)][hashtable]$Index,
        [Parameter(Mandatory, Position = 1)][string]$GameId
    )

    if ($Index.GameIds.Contains($GameId)) {
        return $true
    }
    foreach ($arguments in $Index.Arguments) {
        if ($arguments.IndexOf($GameId, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
            return $true
        }
    }
    return $false
}

<#
Strip trademark symbols and control characters, and fold line breaks into spaces.
Accented and non-Latin characters are kept.
#>
function Format-GameName {
    param (
        [string]$Name
    )

    return ((($Name -replace '\s+', ' ') -replace '[\u2122\u00AE\u00A9\p{Cc}]', '') -replace ' {2,}', ' ').Trim()
}

function New-EmulatedGame {
    param (
        [Parameter(Mandatory)]$Emulator,
        $Platform,
        [Parameter(Mandatory)][string]$GameId,
        [Parameter(Mandatory)][string]$Name,
        [string]$RegionName,
        [Parameter(Mandatory)][string]$InstallDirectory,
        [Parameter(Mandatory)][string]$Arguments
    )

    $game = New-Object "Playnite.SDK.Models.Game"
    $game.GameId = $GameId
    $game.Name = $Name
    $game.InstallDirectory = $InstallDirectory
    $game.IsInstalled = $true
    if ($Platform) {
        $game.PlatformIds = $Platform.Id
    }
    $regionId = Get-RegionId $RegionName
    if ($regionId) {
        $game.RegionIds = $regionId
    }

    $action = New-Object "Playnite.SDK.Models.GameAction"
    $action.Type = "Emulator"
    $action.Name = $Name
    $action.IsPlayAction = $true
    $action.OverrideDefaultArgs = $true
    $action.Arguments = $Arguments
    $action.EmulatorId = $Emulator.Id
    $action.EmulatorProfileId = ($Emulator.AllProfiles | Select-Object -First 1).Id
    $game.GameActions = $action

    $__logger.Trace("New-EmulatedGame - gameId=$($GameId), name=$($Name), region=$($RegionName), arguments=$($Arguments)")
    return $game
}

<#
Read a text file, failing with a readable message if it doesn't exist.
#>
function Read-TextFile {
    param (
        [Parameter(Mandatory)][string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Configuration file not found: $Path"
    }
    $__logger.Trace("Read-TextFile - path=$($Path)")
    return [IO.File]::ReadAllText($Path)
}

<#
Return the trimmed value of the named group 'v' of the first match of Pattern in Text, or $null.
#>
function Get-RegexGroupValue {
    param (
        [Parameter(Mandatory, Position = 0)][AllowEmptyString()][string]$Text,
        [Parameter(Mandatory, Position = 1)][string]$Pattern
    )

    $match = [regex]::Match($Text, $Pattern)
    if (-not $match.Success) {
        return $null
    }
    return $match.Groups['v'].Value.Trim()
}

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
