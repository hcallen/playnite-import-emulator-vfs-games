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
Import one emulator's games (a menu item). Failures are shown in an error dialog.
#>
function Import-VFSGames {
    param (
        [Parameter(Mandatory)][string]$EmulatorId
    )

    $definition = $script:EmulatorDefinitions[$EmulatorId]
    try {
        $emulator = Find-Emulator $EmulatorId
        if (-not $emulator) {
            throw "Unable to locate $($definition.DisplayName). Add it to Playnite's emulator configuration first."
        }
        [void](Invoke-VFSImport $definition $emulator)
    }
    catch {
        $__logger.Error("Importing $($definition.DisplayName) games failed: $($_.Exception.Message)")
        $PlayniteApi.Dialogs.ShowErrorMessage($_.Exception.Message, "Import Emulator VFS Games")
    }
}

<#
Import games for every supported emulator that is set up in Playnite, then show one summary.
Emulators that aren't set up are listed but not treated as errors.
#>
function Invoke-ImportAll {
    $lines = @()
    $totalAdded = 0

    foreach ($definition in $script:EmulatorDefinitions.Values) {
        $emulator = Find-Emulator $definition.EmulatorId
        if (-not $emulator) {
            $lines += "$($definition.DisplayName): not set up in Playnite"
            continue
        }

        try {
            $added = Invoke-VFSImport $definition $emulator
            $totalAdded += $added
            $lines += "$($definition.DisplayName): $($added) added"
        }
        catch {
            $__logger.Error("Importing $($definition.DisplayName) games failed: $($_.Exception.Message)")
            $lines += "$($definition.DisplayName): failed - $($_.Exception.Message)"
        }
    }

    $__logger.Info("Import all: added $($totalAdded) game(s)")
    $PlayniteApi.Dialogs.ShowMessage("Added $($totalAdded) game(s).`n`n$($lines -join "`n")", "Import Emulator VFS Games")
}

<#
Import all games installed to an emulator's virtual file system. Returns the number of games added;
throws if the emulator's games folder can't be found.
#>
function Invoke-VFSImport {
    param (
        [Parameter(Mandatory, Position = 0)][hashtable]$Definition,
        [Parameter(Mandatory, Position = 1)]$Emulator
    )

    $__logger.Trace("Invoke-VFSImport - emulator=$($Emulator.Name), installDir=$($Emulator.InstallDir)")
    $platform = Get-Platform $Definition

    $searchPath = & $Definition.GetSearchPath $Emulator
    $__logger.Trace("Invoke-VFSImport - searchPath=$($searchPath)")
    if (-not (Test-Path -LiteralPath $searchPath -PathType Container)) {
        throw "No installed games folder found at $($searchPath). Either nothing has been installed to $($Definition.DisplayName) yet, or it stores games somewhere else (check its settings)."
    }

    if ($Definition.GetGameDirs) {
        $gameDirs = @(& $Definition.GetGameDirs $searchPath)
    }
    else {
        $gameDirs = @(Get-ChildItem -LiteralPath $searchPath -Directory | Where-Object { $_.Name -cmatch $Definition.GameDirPattern })
    }
    $__logger.Info("$($Definition.DisplayName): found $($gameDirs.Count) game installations")

    $existingGames = Get-ExistingGameIndex
    $addedCount = 0

    foreach ($gameDir in $gameDirs) {
        # One unreadable game shouldn't stop the rest from importing.
        try {
            $gameInfo = & $Definition.GetGameInfo $gameDir.FullName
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

            $game = New-EmulatedGame -Emulator $Emulator -Platform $platform -GameId $gameInfo.GameId -Name $gameName `
                -RegionName $gameInfo.RegionName -InstallDirectory $gameDir.FullName `
                -Arguments (& $Definition.GetArguments $gameInfo)

            $PlayniteApi.Database.Games.Add($game)
            [void]$existingGames.GameIds.Add($game.GameId)
            $addedCount++
            $__logger.Info("Added game: $($gameName)")
        }
        catch {
            $__logger.Warn("Skipped game: $($gameDir.FullName) ($($_.Exception.Message))")
        }
    }

    $__logger.Info("$($Definition.DisplayName): added $($addedCount) game(s)")
    return $addedCount
}

<#
Get the first emulator configured in Playnite with the given built-in emulator ID, or $null.
#>
function Find-Emulator {
    param (
        [Parameter(Mandatory)][string]$EmulatorId
    )

    $emulator = $PlayniteApi.Database.Emulators | Where-Object { $_.BuiltInConfigId -eq $EmulatorId } | Select-Object -First 1
    $__logger.Trace("Find-Emulator - id=$($EmulatorId), found=$($emulator.Name), installDir=$($emulator.InstallDir)")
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
Return the value of Key in [Section] of an INI file, or $null.
#>
function Get-IniValue {
    param (
        [Parameter(Mandatory, Position = 0)][string]$Path,
        [Parameter(Mandatory, Position = 1)][string]$Section,
        [Parameter(Mandatory, Position = 2)][string]$Key
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return $null
    }

    $inSection = $false
    foreach ($line in [IO.File]::ReadAllLines($Path)) {
        $trimmed = $line.Trim()
        if ($trimmed -match '^\[(?<name>[^\]]+)\]$') {
            $inSection = ($Matches['name'] -eq $Section)
        }
        elseif ($inSection -and ($trimmed -match "^$([regex]::Escape($Key))\s*=\s*(?<value>.*)$")) {
            return $Matches['value'].Trim()
        }
    }
    return $null
}
