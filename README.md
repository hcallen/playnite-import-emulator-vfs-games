# Import Emulator VFS (Virtual File System) Games
Extension for [Playnite](https://playnite.link/) to import games installed to an emulator's VFS.
*Currently supports RPCS3, Vita3k and Cemu.*

**Notes**

* The target emulator must be configured in Playnite.
* The first Emulator found configured in Playnite for the target emulator is used for import configuration.
* The target emulator configuration file(s) are parsed to determine the VFS path.
* For RPCS3 & Vita3k, the game's [PARAM.SFO](https://www.psdevwiki.com/ps3/PARAM.SFO) file is used to define the game's metadata.
* For Cemu, games installed to the MLC folder (`mlc01/usr/title/00050000`) are imported, using each game's `meta/meta.xml` for its metadata. Updates and DLC are not imported as separate games; Cemu applies them automatically.
  * The MLC path is read from Cemu's `settings.xml`, looked up in the same order Cemu uses: `<Cemu dir>\portable\`, then `<Cemu dir>\`, then `%APPDATA%\Cemu\`. If no custom MLC path is set, the default `mlc01` folder in that location is used.
  * Games are launched with `--title-id`, which requires Cemu 2.0-44 or newer.
  * Games that Cemu loads from its game paths (`.wua`, `.wud`/`.wux` or unpacked game folders) are not imported, since they aren't installed to the MLC folder. Playnite's built-in emulated game scanner can import those.
* A game will not be imported if its Game ID already exists in the Playnite database, or if any Game Action's Arguments contain the Game ID.

## Installation
Download and open the most recent Playnite Extension (.pext) file from [Releases](https://github.com/hcallen/playnite-import-emulator-vfs-games/releases).

## Usage

Select the target emulator from "Import Emulator VFS Games" sub-menu; found in the main menu, under the "Extensions" sub-menu (only available in Desktop mode).

## Adding an emulator

Each supported emulator is a single entry in [`lib/emulator-definitions.ps1`](import-emulator-vfs-games/lib/emulator-definitions.ps1), keyed by its Playnite built-in emulator ID. An entry says where the emulator keeps its installed games, which folders are games, how to read a game's ID, name and region, and the arguments that launch it. The import itself (`Import-VFSGames` in [`lib/import-emu-vfs-games-shared.ps1`](import-emulator-vfs-games/lib/import-emu-vfs-games-shared.ps1)) is shared by all emulators.

To add one, add an entry there and a matching `Import-<DisplayName>VFSGames` function (exported) in [`import-emu-vfs-games.psm1`](import-emulator-vfs-games/import-emu-vfs-games.psm1), since Playnite calls menu actions by function name.
