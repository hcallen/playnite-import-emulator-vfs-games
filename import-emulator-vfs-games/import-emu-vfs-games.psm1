# Playnite imports this module with Import-Module, so $PSScriptRoot is available here.
# ($CurrentExtensionInstallPath is only set after the import finishes.)
# Playnite discards errors raised while importing a module, so log them here.
try {
    . ([IO.Path]::Combine($PSScriptRoot, 'lib', 'import-emu-vfs-games-shared.ps1'))
    . ([IO.Path]::Combine($PSScriptRoot, 'lib', 'file-formats.ps1'))
    . ([IO.Path]::Combine($PSScriptRoot, 'lib', 'emulator-definitions.ps1'))
    $__logger.Trace("Loaded from $($PSScriptRoot); emulators: $(@($script:EmulatorDefinitions.Keys) -join ', ')")
}
catch {
    $__logger.Error("Failed to load from '$($PSScriptRoot)': $($_.Exception.Message)$([Environment]::NewLine)$($_.InvocationInfo.PositionMessage)")
    throw
}

<#
Entry points called by Playnite.

Playnite runs exported functions outside the module's session state, so module-level variables and
private functions aren't visible to them directly. Each entry point therefore runs its body inside
the module with `& $MyInvocation.MyCommand.Module { ... }`.

Playnite calls menu actions by function name, so each emulator needs its own Import-*VFSGames function.
#>

function GetMainMenuItems() {
    param($getMainMenuItemsArgs)
    & $MyInvocation.MyCommand.Module { Get-ImportMenuItems }
}

function Import-RPCS3VFSGames() {
    param($scriptMainMenuItemActionArgs)
    & $MyInvocation.MyCommand.Module { Import-VFSGames 'rpcs3' }
}

function Import-Vita3kVFSGames() {
    param($scriptMainMenuItemActionArgs)
    & $MyInvocation.MyCommand.Module { Import-VFSGames 'vita3k' }
}

function Import-CemuVFSGames() {
    param($scriptMainMenuItemActionArgs)
    & $MyInvocation.MyCommand.Module { Import-VFSGames 'cemu' }
}

function Import-DolphinVFSGames() {
    param($scriptMainMenuItemActionArgs)
    & $MyInvocation.MyCommand.Module { Import-VFSGames 'dolphin' }
}

function Import-XeniaVFSGames() {
    param($scriptMainMenuItemActionArgs)
    & $MyInvocation.MyCommand.Module { Import-VFSGames 'xenia' }
}

function Import-XeniaEdgeVFSGames() {
    param($scriptMainMenuItemActionArgs)
    & $MyInvocation.MyCommand.Module { Import-VFSGames 'xenia_edge' }
}

function Import-AllVFSGames() {
    param($scriptMainMenuItemActionArgs)
    & $MyInvocation.MyCommand.Module { Invoke-ImportAll }
}

function Get-ImportMenuItems {
    if (-not $script:EmulatorDefinitions) {
        $__logger.Error("GetMainMenuItems: emulator definitions are not loaded")
        return
    }

    $section = "@Import Emulator VFS Games"
    foreach ($definition in $script:EmulatorDefinitions.Values) {
        New-MenuItem $section $definition.DisplayName "Import-$($definition.DisplayName -replace '[^A-Za-z0-9]', '')VFSGames"
    }
    New-MenuItem $section '-' ''
    New-MenuItem $section 'All emulators' 'Import-AllVFSGames'
}

function New-MenuItem {
    param ([string]$Section, [string]$Description, [string]$FunctionName)

    $menuItem = New-Object Playnite.SDK.Plugins.ScriptMainMenuItem
    $menuItem.MenuSection = $Section
    $menuItem.Description = $Description
    $menuItem.FunctionName = $FunctionName
    return $menuItem
}

Export-ModuleMember -Function GetMainMenuItems, Import-AllVFSGames, Import-RPCS3VFSGames, Import-Vita3kVFSGames, Import-CemuVFSGames,
    Import-DolphinVFSGames, Import-XeniaVFSGames, Import-XeniaEdgeVFSGames
