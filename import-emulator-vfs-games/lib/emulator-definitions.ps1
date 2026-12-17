<#
One entry per supported emulator. The key is the emulator's Playnite built-in ID (Emulator.BuiltInConfigId).

  DisplayName     Menu label; also names the Import-<DisplayName>VFSGames entry point in the .psm1
  PlatformName    Playnite platform name (fallback when PlatformSpecId isn't found)
  PlatformSpecId  Playnite built-in platform ID
  GameDirPattern  Case-sensitive regex a folder name in the search path must match to be considered
  GetSearchPath   { param($Emulator) } -> folder that contains one sub-folder per installed game
  GetGameDirs     Optional { param($SearchPath) } -> game folders, when they aren't direct sub-folders
                  matching GameDirPattern
  GetGameInfo     { param($GameDir) } -> @{ GameId; Name; RegionName; IsValid; LaunchPath (optional) },
                  or $null if unreadable
  GetArguments    { param($GameInfo) } -> emulator command-line arguments that launch the game

To add an emulator: add an entry here and an Import-<DisplayName>VFSGames function (DisplayName without
spaces or punctuation) to the .psm1.
#>

<#
Xenia and Xenia Edge (a Xenia Canary fork) share their storage layout, so both definitions come from here.
Installed Xbox Live Arcade packages live in <content root>/<profile XUID>/<title ID>/000D0000/<package>
(Xenia's ContentManager::ResolvePackageRoot).
#>
function New-XeniaDefinition {
    param (
        [Parameter(Mandatory)][string]$DisplayName
    )

    return @{
        DisplayName    = $DisplayName
        PlatformName   = 'Microsoft Xbox 360'
        PlatformSpecId = 'xbox360'
        GameDirPattern = '^[0-9A-Fa-f]{8}$'

        GetSearchPath  = {
            param($Emulator)
            Get-XeniaContentRoot $Emulator
        }

        # Game folders are two levels down: one folder per profile (or 0000000000000000 for content
        # shared by all profiles), then one per title.
        GetGameDirs    = {
            param($SearchPath)
            Get-ChildItem -LiteralPath $SearchPath -Directory | Where-Object { $_.Name -match '^[0-9A-Fa-f]{16}$' } |
                ForEach-Object { Get-ChildItem -LiteralPath $_.FullName -Directory } |
                Where-Object { ($_.Name -match '^[0-9A-Fa-f]{8}$') -and (Test-Path -LiteralPath ([IO.Path]::Combine($_.FullName, '000D0000')) -PathType Container) }
        }

        GetGameInfo    = {
            param($GameDir)

            $package = Get-ChildItem -LiteralPath ([IO.Path]::Combine($GameDir, '000D0000')) -File |
                ForEach-Object { ConvertFrom-XContentHeader $_.FullName } |
                Where-Object { $_ -and ($_.ContentType -eq 0x000D0000) } | Select-Object -First 1
            if (-not $package) {
                return $null
            }

            @{
                GameId     = $package.TitleId
                Name       = $(if ($package.DisplayName) { $package.DisplayName } else { $package.TitleName })
                RegionName = $null
                IsValid    = $true
                LaunchPath = $package.Path
            }
        }

        GetArguments   = {
            param($GameInfo)
            "`"$($GameInfo.LaunchPath)`""
        }
    }
}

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
            param($GameInfo)
            "--no-gui `"%RPCS3_GAMEID%:$($GameInfo.GameId)`""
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
            param($GameInfo)
            "-r $($GameInfo.GameId)"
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
            param($GameInfo)
            # --title-id requires Cemu 2.0-44 or newer; -f matches Playnite's default Cemu profile (fullscreen).
            "-f --title-id $($GameInfo.GameId)"
        }
    }

    dolphin    = @{
        DisplayName    = 'Dolphin'
        PlatformName   = 'Nintendo Wii'
        PlatformSpecId = 'nintendo_wii'
        # Channels, WiiWare and Virtual Console titles installed to the NAND live in title/00010001/<title ID low>.
        GameDirPattern = '^[0-9A-Fa-f]{8}$'

        GetSearchPath  = {
            param($Emulator)

            $userPath = Get-DolphinUserPath $Emulator
            $nandRoot = Get-IniValue ([IO.Path]::Combine($userPath, 'Config', 'Dolphin.ini')) 'General' 'NANDRootPath'
            if ([string]::IsNullOrWhiteSpace($nandRoot)) {
                $nandRoot = [IO.Path]::Combine($userPath, 'Wii')
            }
            elseif (-not [IO.Path]::IsPathRooted($nandRoot)) {
                $nandRoot = [IO.Path]::GetFullPath([IO.Path]::Combine($Emulator.InstallDir, $nandRoot))
            }

            [IO.Path]::Combine($nandRoot, 'title', '00010001')
        }

        GetGameInfo    = {
            param($GameDir)

            $tmdPath = [IO.Path]::Combine($GameDir, 'content', 'title.tmd')
            if (-not (Test-Path -LiteralPath $tmdPath -PathType Leaf)) {
                return $null
            }
            $tmd = ConvertFrom-WiiTmd ([IO.File]::ReadAllBytes($tmdPath))
            if (-not $tmd) {
                return $null
            }

            # The banner (and the channel's name) is in the content with index 0, stored as <content ID>.app.
            $bannerContent = $tmd.Contents | Where-Object { $_.Index -eq 0 } | Select-Object -First 1
            $bannerPath = $null
            if ($bannerContent) {
                $bannerPath = [IO.Path]::Combine($GameDir, 'content', ('{0:x8}.app' -f $bannerContent.Id))
            }
            $hasBanner = $bannerPath -and (Test-Path -LiteralPath $bannerPath -PathType Leaf)

            @{
                GameId     = $tmd.TitleId
                Name       = $(if ($hasBanner) { Get-WiiBannerName $bannerPath } else { $null })
                RegionName = Get-WiiRegionName $tmd.Region
                IsValid    = ($tmd.TitleId -like '00010001*') -and $hasBanner
            }
        }

        GetArguments   = {
            param($GameInfo)
            # --batch matches Playnite's default Dolphin profile (no Dolphin window around the game).
            "--batch --nand_title=$($GameInfo.GameId)"
        }
    }

    xenia      = (New-XeniaDefinition 'Xenia')
    xenia_edge = (New-XeniaDefinition 'Xenia Edge')
}

foreach ($emulatorId in @($script:EmulatorDefinitions.Keys)) {
    $script:EmulatorDefinitions[$emulatorId].EmulatorId = $emulatorId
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

<#
Wii TMD region codes (Dolphin's DiscIO::Region): 0 NTSC-J, 1 NTSC-U, 2 PAL, 3 region free, 4 NTSC-K.
#>
function Get-WiiRegionName {
    param ($Region)

    switch ($Region) {
        0 { 'Japan' }
        1 { 'USA' }
        2 { 'Europe' }
        3 { 'World' }
        4 { 'Korea' }
        default { $null }
    }
}

<#
Get Dolphin's user directory. Mirrors Dolphin's own lookup on Windows (UICommon::SetUserDirectory):
  1. portable.txt next to Dolphin.exe, or HKCU\Software\Dolphin Emulator\LocalUserConfig = 1 -> <Dolphin dir>\User
  2. HKCU\Software\Dolphin Emulator\UserConfigPath                                        -> that path
  3. Documents\Dolphin Emulator, if it exists (the default before Dolphin PR #10708)
  4. %APPDATA%\Dolphin Emulator
#>
function Get-DolphinUserPath {
    param (
        [Parameter(Mandatory)]$Emulator
    )

    $registryKey = 'HKCU:\Software\Dolphin Emulator'
    $registry = $null
    if (Test-Path -LiteralPath $registryKey) {
        $registry = Get-ItemProperty -LiteralPath $registryKey -ErrorAction SilentlyContinue
    }

    $documentsPath = [IO.Path]::Combine([Environment]::GetFolderPath('MyDocuments'), 'Dolphin Emulator')

    if ((Test-Path -LiteralPath ([IO.Path]::Combine($Emulator.InstallDir, 'portable.txt')) -PathType Leaf) -or
        ($registry -and $registry.LocalUserConfig)) {
        $userPath = [IO.Path]::Combine($Emulator.InstallDir, 'User')
    }
    elseif ($registry -and $registry.UserConfigPath) {
        $userPath = $registry.UserConfigPath
    }
    elseif (Test-Path -LiteralPath $documentsPath -PathType Container) {
        $userPath = $documentsPath
    }
    else {
        $userPath = [IO.Path]::Combine([Environment]::GetFolderPath('ApplicationData'), 'Dolphin Emulator')
    }

    $__logger.Trace("Get-DolphinUserPath - userPath=$($userPath)")
    return $userPath
}

<#
Get Xenia's content root (Xenia's xenia_main.cc):
  - Storage root: the Xenia folder if it's portable (portable.txt, a config file or a content folder there;
    Xenia Canary is portable by default on Windows), otherwise Documents\Xenia.
    A storage_root set in the config file overrides it.
  - Content root: content_root from the config file (relative paths are under the storage root),
    otherwise <storage root>\content.
#>
function Get-XeniaContentRoot {
    param (
        [Parameter(Mandatory)]$Emulator
    )

    $installDir = $Emulator.InstallDir
    $isPortable = (Test-Path -LiteralPath ([IO.Path]::Combine($installDir, 'portable.txt')) -PathType Leaf) -or
        (Test-Path -LiteralPath ([IO.Path]::Combine($installDir, 'content')) -PathType Container) -or
        (@(Get-ChildItem -LiteralPath $installDir -Filter '*.config.toml' -File -ErrorAction SilentlyContinue).Count -gt 0)

    if ($isPortable) {
        $storageRoot = $installDir
    }
    else {
        $storageRoot = [IO.Path]::Combine([Environment]::GetFolderPath('MyDocuments'), 'Xenia')
    }

    $configFile = Get-ChildItem -LiteralPath $storageRoot -Filter '*.config.toml' -File -ErrorAction SilentlyContinue | Select-Object -First 1
    $contentRoot = $null
    if ($configFile) {
        $config = Read-TextFile $configFile.FullName
        $configStorageRoot = Get-TomlStringValue $config 'storage_root'
        if ($configStorageRoot) {
            $storageRoot = [IO.Path]::GetFullPath([IO.Path]::Combine($installDir, $configStorageRoot))
        }
        $contentRoot = Get-TomlStringValue $config 'content_root'
    }

    if (-not $contentRoot) {
        $contentRoot = [IO.Path]::Combine($storageRoot, 'content')
    }
    elseif (-not [IO.Path]::IsPathRooted($contentRoot)) {
        $contentRoot = [IO.Path]::Combine($storageRoot, $contentRoot)
    }

    $contentRoot = [IO.Path]::GetFullPath($contentRoot)
    $__logger.Trace("Get-XeniaContentRoot - storageRoot=$($storageRoot), contentRoot=$($contentRoot)")
    return $contentRoot
}

<#
Read a basic-string value (key = "value") from TOML text, or $null if it's missing or empty.
#>
function Get-TomlStringValue {
    param (
        [Parameter(Mandatory, Position = 0)][AllowEmptyString()][string]$Text,
        [Parameter(Mandatory, Position = 1)][string]$Key
    )

    $value = Get-RegexGroupValue $Text "(?m)^\s*$([regex]::Escape($Key))\s*=\s*`"(?<v>(?:[^`"\\]|\\.)*)`""
    if ($value) {
        return [regex]::Unescape($value)
    }
    return $null
}
