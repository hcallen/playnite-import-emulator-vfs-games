<#
One entry per supported emulator. The key is the emulator's Playnite built-in ID (Emulator.BuiltInConfigId).

  DisplayName     Menu label; also names the Import-<DisplayName>VFSGames entry point in the .psm1
  PlatformName    Playnite platform name (fallback when PlatformSpecId isn't found)
  PlatformSpecId  Playnite built-in platform ID
  GameDirPattern  Case-sensitive regex a folder name in the search path must match to be considered
  GetSearchPath   { param($Emulator) } -> folder that contains one sub-folder per installed game
  GetGameInfo     { param($GameDir) } -> @{ GameId; Name; RegionName; IsValid }, or $null if unreadable
  GetArguments    { param($GameId) } -> emulator command-line arguments that launch the game

To add an emulator: add an entry here and an Import-<DisplayName>VFSGames function to the .psm1.
#>

$script:EmulatorDefinitions = [ordered]@{

    rpcs3  = @{
        DisplayName    = 'RPCS3'
        PlatformName   = 'Sony PlayStation 3'
        PlatformSpecId = 'sony_playstation3'
        GameDirPattern = '^NP'

        GetSearchPath  = {
            param($Emulator)

            $configPath = [IO.Path]::Combine($Emulator.InstallDir, 'config', 'vfs.yml')
            $content = Read-TextFile $configPath

            $emulatorDir = Get-RegexGroupValue $content '\$\(EmulatorDir\):\s?"(?<v>.*)"'
            if (-not $emulatorDir) {
                $emulatorDir = $Emulator.InstallDir
            }

            $hddPath = Get-RegexGroupValue $content '/dev_hdd0/:(?<v>.*)'
            if (-not $hddPath) {
                throw "Unable to find the /dev_hdd0/ path in $configPath"
            }
            $hddPath = $hddPath.TrimEnd('/', '\').Replace('$(EmulatorDir)', "$($emulatorDir)\")

            [IO.Path]::Combine($hddPath, 'game')
        }

        GetGameInfo    = {
            param($GameDir)

            $sfoPath = @(
                [IO.Path]::Combine($GameDir, 'C00', 'PARAM.SFO'),
                [IO.Path]::Combine($GameDir, 'PARAM.SFO')
            ) | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
            if (-not $sfoPath) {
                return $null
            }

            $sfo = ConvertFrom-ParamSfo ([IO.File]::ReadAllBytes($sfoPath))
            if (-not $sfo) {
                return $null
            }

            # Only PSN (NP*) HDD games; disc games' HDD folders only hold patches and data.
            @{
                GameId     = $sfo.TITLE_ID
                Name       = $sfo.TITLE
                RegionName = Get-PS3RegionName $sfo.TITLE_ID
                IsValid    = ($sfo.TITLE_ID -clike 'NP*') -and ($sfo.CATEGORY -eq 'HG')
            }
        }

        GetArguments   = {
            param($GameId)
            "--no-gui `"%RPCS3_GAMEID%:$($GameId)`""
        }
    }

    vita3k = @{
        DisplayName    = 'Vita3k'
        PlatformName   = 'Sony PlayStation Vita'
        PlatformSpecId = 'sony_vita'
        GameDirPattern = '^PCS'

        GetSearchPath  = {
            param($Emulator)

            $configPath = [IO.Path]::Combine($Emulator.InstallDir, 'config.yml')
            $prefPath = Get-RegexGroupValue (Read-TextFile $configPath) 'pref-path:(?<v>.*)'
            if (-not $prefPath) {
                throw "Unable to find pref-path in $configPath"
            }

            [IO.Path]::Combine($prefPath.Trim('"', "'"), 'ux0', 'app')
        }

        GetGameInfo    = {
            param($GameDir)

            $sfoPath = [IO.Path]::Combine($GameDir, 'sce_sys', 'param.sfo')
            if (-not (Test-Path -LiteralPath $sfoPath -PathType Leaf)) {
                return $null
            }

            $sfo = ConvertFrom-ParamSfo ([IO.File]::ReadAllBytes($sfoPath))
            if (-not $sfo) {
                return $null
            }

            @{
                GameId     = $sfo.TITLE_ID
                Name       = $sfo.TITLE
                RegionName = Get-VitaRegionName $sfo.TITLE_ID
                IsValid    = $sfo.TITLE_ID -clike 'PCS*'
            }
        }

        GetArguments   = {
            param($GameId)
            "-r $($GameId)"
        }
    }

    cemu   = @{
        DisplayName    = 'Cemu'
        PlatformName   = 'Nintendo Wii U'
        PlatformSpecId = 'nintendo_wiiu'
        # Installed base games live in mlc01/usr/title/00050000/<title ID low>. Updates (0005000E) and
        # DLC (0005000C) are skipped; Cemu applies them automatically.
        GameDirPattern = '^[0-9A-Fa-f]{8}$'

        GetSearchPath  = {
            param($Emulator)

            $userDataPath = Get-CemuUserDataPath $Emulator
            $settingsPath = [IO.Path]::Combine($userDataPath, 'settings.xml')

            # Cemu only writes settings.xml after its first run; without it the default mlc01 is used.
            $mlcPath = $null
            if (Test-Path -LiteralPath $settingsPath -PathType Leaf) {
                try {
                    $mlcPath = ([xml](Read-TextFile $settingsPath)).content.mlc_path
                }
                catch {
                    $__logger.Warn("Unable to parse $($settingsPath): $($_.Exception.Message)")
                }
            }
            else {
                $__logger.Warn("Cemu settings file not found: $($settingsPath). Using default mlc01 path.")
            }

            if ([string]::IsNullOrWhiteSpace($mlcPath)) {
                $mlcPath = [IO.Path]::Combine($userDataPath, 'mlc01')
            }
            else {
                $mlcPath = $mlcPath.Trim()
                if (-not [IO.Path]::IsPathRooted($mlcPath)) {
                    $mlcPath = [IO.Path]::GetFullPath([IO.Path]::Combine($Emulator.InstallDir, $mlcPath))
                }
            }

            [IO.Path]::Combine($mlcPath, 'usr', 'title', '00050000')
        }

        GetGameInfo    = {
            param($GameDir)

            $metaPath = [IO.Path]::Combine($GameDir, 'meta', 'meta.xml')
            if (-not (Test-Path -LiteralPath $metaPath -PathType Leaf)) {
                return $null
            }

            $meta = ConvertFrom-CemuMetaXml $metaPath

            # A title without a code folder is only partly installed.
            @{
                GameId     = $meta.TitleId
                Name       = $meta.Title
                RegionName = Get-WiiURegionName $meta.Region
                IsValid    = ($meta.TitleId -match '^00050000[0-9A-F]{8}$') -and
                             (Test-Path -LiteralPath ([IO.Path]::Combine($GameDir, 'code')) -PathType Container)
            }
        }

        GetArguments   = {
            param($GameId)
            # --title-id requires Cemu 2.0-44 or newer; -f matches Playnite's default Cemu profile (fullscreen).
            "-f --title-id $($GameId)"
        }
    }
}

<#
PS3 title IDs encode the region in the third character, e.g. NPUB30001 -> USA.
#>
function Get-PS3RegionName {
    param ([string]$TitleId)

    if ((-not $TitleId) -or ($TitleId.Length -lt 3)) {
        return $null
    }
    switch -CaseSensitive ($TitleId[2]) {
        'A' { 'Asia' }
        'E' { 'Europe' }
        'H' { 'Hong Kong' }
        'J' { 'Japan' }
        'K' { 'Korea' }
        'U' { 'USA' }
        default { $null }
    }
}

<#
PS Vita title IDs encode the region in the fourth character, e.g. PCSE00001 -> USA.
#>
function Get-VitaRegionName {
    param ([string]$TitleId)

    if ((-not $TitleId) -or ($TitleId.Length -lt 4)) {
        return $null
    }
    switch -CaseSensitive ($TitleId[3]) {
        { $_ -in 'A', 'E' } { 'USA' }
        { $_ -in 'B', 'F' } { 'Europe' }
        { $_ -in 'C', 'G' } { 'Japan' }
        { $_ -in 'D', 'H' } { 'Asia' }
        default { $null }
    }
}

<#
Wii U meta.xml <region> is a bitmask: 0x01 JPN, 0x02 USA, 0x04 EUR, 0x08 AUS, 0x10 CHN, 0x20 KOR, 0x40 TWN.
#>
function Get-WiiURegionName {
    param ($Region)

    if ($null -eq $Region) { return $null }
    if (($Region -band 0x07) -eq 0x07) { return 'World' }
    if ($Region -band 0x02) { return 'USA' }
    if ($Region -band 0x04) { return 'Europe' }
    if ($Region -band 0x01) { return 'Japan' }
    if ($Region -band 0x08) { return 'Australia' }
    if ($Region -band 0x10) { return 'China' }
    if ($Region -band 0x20) { return 'Korea' }
    if ($Region -band 0x40) { return 'Asia' }
    return $null
}

<#
Get Cemu's user data directory (where settings.xml and the default mlc01 live).
Mirrors Cemu's own lookup order on Windows:
  1. <Cemu dir>\portable\    (portable mode)
  2. <Cemu dir>\             (if settings.xml exists there; pre-2.0-89 installs)
  3. %APPDATA%\Cemu\
#>
function Get-CemuUserDataPath {
    param (
        [Parameter(Mandatory)]$Emulator
    )

    $portablePath = [IO.Path]::Combine($Emulator.InstallDir, 'portable')
    $legacySettingsPath = [IO.Path]::Combine($Emulator.InstallDir, 'settings.xml')

    if (Test-Path -LiteralPath $portablePath -PathType Container) {
        $userDataPath = $portablePath
    }
    elseif (Test-Path -LiteralPath $legacySettingsPath -PathType Leaf) {
        $userDataPath = $Emulator.InstallDir
    }
    else {
        $userDataPath = [IO.Path]::Combine([Environment]::GetFolderPath('ApplicationData'), 'Cemu')
    }

    $__logger.Trace("Get-CemuUserDataPath - userDataPath=$($userDataPath)")
    return $userDataPath
}
