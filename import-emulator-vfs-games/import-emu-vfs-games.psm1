# Playnite imports this module with Import-Module, so $PSScriptRoot is available here.
# ($CurrentExtensionInstallPath is only set after the import finishes.)
# Playnite discards errors raised while importing a module, so log them here.
try {
    . ([IO.Path]::Combine($PSScriptRoot, 'lib', 'import-emu-vfs-games-shared.ps1'))
    . ([IO.Path]::Combine($PSScriptRoot, 'lib', 'emulator-definitions.ps1'))
    $__logger.Info("Loaded from $($PSScriptRoot); emulators: $(@($script:EmulatorDefinitions.Keys) -join ', ')")
}
catch {
    $__logger.Error("Failed to load from '$($PSScriptRoot)': $($_.Exception.Message)$([Environment]::NewLine)$($_.InvocationInfo.PositionMessage)")
    throw
}

function GetMainMenuItems() {
    param($getMainMenuItemsArgs)

    if (-not $script:EmulatorDefinitions) {
        $__logger.Error("GetMainMenuItems: emulator definitions are not loaded")
        return
    }

    foreach ($definition in $script:EmulatorDefinitions.Values) {
        $menuItem = New-Object Playnite.SDK.Plugins.ScriptMainMenuItem
        $menuItem.Description = $definition.DisplayName
        $menuItem.MenuSection = "@Import Emulator VFS Games"
        $menuItem.FunctionName = "Import-$($definition.DisplayName)VFSGames"
        $menuItem
    }
}

# Playnite calls menu actions by function name, so each emulator needs its own entry point.
function Import-RPCS3VFSGames() {
    param($scriptMainMenuItemActionArgs)
    Import-VFSGames 'rpcs3'
}

function Import-Vita3kVFSGames() {
    param($scriptMainMenuItemActionArgs)
    Import-VFSGames 'vita3k'
}

function Import-CemuVFSGames() {
    param($scriptMainMenuItemActionArgs)
    Import-VFSGames 'cemu'
}

Export-ModuleMember -Function GetMainMenuItems, Import-RPCS3VFSGames, Import-Vita3kVFSGames, Import-CemuVFSGames
