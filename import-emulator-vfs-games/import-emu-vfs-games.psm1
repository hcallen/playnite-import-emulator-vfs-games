# Playnite imports this module with Import-Module, so $PSScriptRoot is available here.
# ($CurrentExtensionInstallPath is only set after the import finishes.)
. ([IO.Path]::Combine($PSScriptRoot, 'lib', 'import-emu-vfs-games-shared.ps1'))
. ([IO.Path]::Combine($PSScriptRoot, 'lib', 'emulator-definitions.ps1'))

function GetMainMenuItems() {
    param($getMainMenuItemsArgs)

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
