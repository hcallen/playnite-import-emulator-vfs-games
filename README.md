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
* A game will not be imported if the Game ID is already exists in the Playnite database or if there a Game Action's Arguments that contain the Game ID.

## Installation
Download and open the most recent Playnite Extension (.pext) file from [Releases](https://github.com/hcallen/playnite-import-emulator-vfs-games/releases).

## Usage

Select the target emulator from "Import Emulator VFS Games" sub-menu; found in the main menu, under the "Extensions" sub-menu (only available in Desktop mode).