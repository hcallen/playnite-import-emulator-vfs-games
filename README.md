# Import Emulator VFS (Virtual File System) Games

A [Playnite](https://playnite.link/) extension that adds games you've installed *inside* an emulator (to its virtual file system or internal storage) to your Playnite library, ready to launch.

Playnite's built-in emulator scanner finds game files such as ISOs and ROMs. It can't see games that were installed into an emulator, like PSN titles installed to RPCS3's `dev_hdd0`. This extension imports those.

## Supported emulators

| Emulator | Platform | What gets imported | Where it looks |
| --- | --- | --- | --- |
| RPCS3 | Sony PlayStation 3 | PSN games (`NP…` title IDs) installed to the virtual HDD | `dev_hdd0/game`, path read from `config/vfs.yml` |
| Vita3k | Sony PlayStation Vita | Installed apps and games (`PCS…` title IDs) | `ux0/app` under `pref-path`, read from `config.yml` |
| Cemu | Nintendo Wii U | Games installed to the MLC folder (internal storage) | `mlc01/usr/title/00050000`, MLC path read from `settings.xml` |
| Dolphin | Nintendo Wii | Channels, WiiWare and Virtual Console titles installed to the NAND | `title/00010001` in the NAND, path read from `Config/Dolphin.ini` |
| Xenia, Xenia Edge | Microsoft Xbox 360 | Installed Xbox Live Arcade games | `content/<profile>/<title ID>/000D0000`, content path read from the Xenia config file |

Each imported game gets:

* its name and title ID (Playnite's *Game ID*)
* the emulator's platform
* the region, worked out from the title ID (PS3, Vita) or the game's region setting (Wii U, Wii). Xbox 360 packages don't record one.
* an install directory
* a play action that launches it through the emulator configured in Playnite

Cover art, descriptions and other metadata aren't imported. Use Playnite's *Download Metadata* afterwards for those.

## Requirements

* Playnite 10, in Desktop mode
* Windows PowerShell 5.1, which Playnite needs for script extensions and which is included with Windows 10 and 11
* The emulator added in Playnite's emulator configuration, with its install folder set. Use Playnite's built-in emulator definition (RPCS3, Vita3K, Cemu, Dolphin, Xenia or Xenia Edge): the extension finds the emulator by that definition, so a custom emulator entry won't work.
* Cemu: version 2.0-44 or newer, for the `--title-id` launch option

## Installation

Download the latest `.pext` file from [Releases](https://github.com/hcallen/playnite-import-emulator-vfs-games/releases) and open it. Playnite installs it after you confirm, then restarts.

To install manually, copy the `import-emulator-vfs-games` folder to `%APPDATA%\Playnite\Extensions\` and restart Playnite.

## Usage

In Playnite's main menu, open **Extensions → Import Emulator VFS Games** and choose the emulator. Its installed games are added to your library. Games that are already in the library are skipped, so it's safe to run again after installing more games.

Choose **All emulators** to import from every supported emulator that's set up in Playnite. When it's done, a summary lists how many games were added for each emulator, which emulators aren't set up, and any that failed.

## How it works

* If more than one emulator of the same type is set up in Playnite, the first one is used.
* The emulator's own configuration file is read to find where its games are installed, so custom paths are picked up.
* Game names, title IDs and regions come from each game's metadata: `PARAM.SFO` for [PS3](https://www.psdevwiki.com/ps3/PARAM.SFO) and Vita, `meta/meta.xml` for Wii U, the title's TMD and banner for Wii, and the package header for Xbox 360.
* A game is skipped if its title ID is already a Game ID in your library, or appears in any game's play action arguments.
* A folder that isn't a complete game (missing or unreadable metadata, a partly installed title, or only DLC) is skipped and logged; the rest still import.

### Emulator notes

**RPCS3**: Only PSN games (`NP…`) are imported. Disc games (`BL…`/`BC…`) can also have a folder under `dev_hdd0/game`, but it only holds their updates and data, so it's skipped. Import disc games with Playnite's own emulator scanner. Games launch with `--no-gui "%RPCS3_GAMEID%:<title ID>"`.

**Vita3k**: Games launch with `-r <title ID>`.

**Cemu**:

* `settings.xml` is looked up the same way Cemu does: in `<Cemu folder>\portable\`, then `<Cemu folder>\` (older installs), then `%APPDATA%\Cemu\`. A custom MLC path set in Cemu is used. Otherwise, `mlc01` in that same folder is used.
* Only base games are imported. Updates and DLC are installed separately to the MLC folder, and Cemu applies them automatically when the game runs.
* Games that Cemu loads from its game paths (`.wua`, `.wud`/`.wux` or unpacked game folders) aren't installed to the MLC folder, so they aren't imported. Playnite's built-in emulator scanner can import those files.
* Games launch with `-f --title-id <title ID>` (fullscreen, like Playnite's default Cemu profile).

**Dolphin**:

* Dolphin's user folder is found the same way Dolphin finds it: `<Dolphin folder>\User` if `portable.txt` is there (or the `LocalUserConfig` registry setting is on), then the `UserConfigPath` registry setting, then `Documents\Dolphin Emulator` (older installs), then `%APPDATA%\Dolphin Emulator`. A custom NAND path (*Config → Paths → Wii NAND Root*) is used.
* Only titles under `title/00010001` are imported: channels you installed from a WAD, such as WiiWare and Virtual Console. Disc games, system channels and DLC are skipped. Import disc games with Playnite's own emulator scanner.
* Names come from the channel's banner, in English where it has one.
* Games launch with `--batch --nand_title=<title ID>`.

**Xenia and Xenia Edge**:

* The content folder is found the same way Xenia finds it: Xenia's own folder if it's portable (Xenia Canary and Xenia Edge are by default), otherwise `Documents\Xenia`. A `storage_root` or `content_root` set in Xenia's config file is used.
* Xbox Live Arcade games installed with *File → Install Content* are imported, from every profile. DLC and title updates are skipped; Xenia applies them when the game runs. Disc games and Games on Demand aren't installed this way, so import them with Playnite's own emulator scanner.
* Games launch with the path to the installed package.

**Not supported (Playnite already covers them)**: Playnite 10 imports installed shadPS4 (PS4) games and installed Azahar (3DS) titles with its own emulator scanner, so they aren't included here.

## Troubleshooting

* **An error dialog appears**: it names the problem, for example an emulator that isn't set up in Playnite, a missing configuration file, or no installed-games folder because nothing has been installed to that emulator yet.
* **A game is missing**: check `%APPDATA%\Playnite\extensions.log`. Every game the extension finds is logged as added or skipped, with the reason. Lines from this extension contain `ImportEmuVFSGames`.
* **The menu doesn't appear**: check `%APPDATA%\Playnite\playnite.log` for a `Loaded script extension` line, or an error mentioning `import-emu-vfs-games.psm1`.

## Adding an emulator

Each emulator is a single entry in [`lib/emulator-definitions.ps1`](import-emulator-vfs-games/lib/emulator-definitions.ps1), keyed by its Playnite built-in emulator ID. An entry has:

| Field | Purpose |
| --- | --- |
| `DisplayName` | Menu label |
| `PlatformName`, `PlatformSpecId` | Playnite platform name and built-in ID |
| `GameDirPattern` | Case-sensitive regex that a game's folder name must match |
| `GetSearchPath` | Returns the folder that holds one sub-folder per installed game |
| `GetGameDirs` | Optional. Returns the game folders, when they aren't direct sub-folders of the search path (Xenia's are two levels down) |
| `GetGameInfo` | Reads a game folder and returns `@{ GameId; Name; RegionName; IsValid }`, plus an optional `LaunchPath` |
| `GetArguments` | Takes that game info and returns the command-line arguments that launch the game |

Parsers for the emulators' metadata files are in [`lib/file-formats.ps1`](import-emulator-vfs-games/lib/file-formats.ps1). The import itself (`Invoke-VFSImport` in [`lib/import-emu-vfs-games-shared.ps1`](import-emulator-vfs-games/lib/import-emu-vfs-games-shared.ps1)) is shared by all emulators, and **All emulators** picks up new entries automatically.

Playnite calls menu actions by function name, so a new emulator also needs a matching `Import-<DisplayName>VFSGames` function in [`import-emu-vfs-games.psm1`](import-emulator-vfs-games/import-emu-vfs-games.psm1), with spaces and punctuation removed from the name (for example `Import-XeniaEdgeVFSGames`), added to its `Export-ModuleMember` line. Like the others, it has to run its body inside the module with `& $MyInvocation.MyCommand.Module { ... }`, because Playnite calls it from outside the module.

## Changelog

**0.5**

* Added Dolphin (Wii): channels, WiiWare and Virtual Console titles installed to the NAND.
* Added Xenia and Xenia Edge (Xbox 360): installed Xbox Live Arcade games.
* Added **All emulators** to the menu, with a summary of what was imported.
* Clearer message when an emulator has no installed games folder yet.

**0.4**

* Added Cemu (Wii U) support.
* Game names keep accented and non-Latin characters. Previously, for example, "Pokémon" was imported as "Pokmon".
* Platforms are matched by Playnite's built-in platform ID, so renamed platforms are still found.
* One unreadable game no longer stops the rest of the import.
* Internal refactor: each emulator is now defined in one place.

## License

See [LICENSE](LICENSE).
