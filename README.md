# The Last of Us Remastered for iOS

Work in progress. The PS4 version of The Last of Us Remastered, recompiled to native ARM64 and drawn with Metal on iPhone and iPad. By [PortLibrary.com](https://portlibrary.com).

<img src="docs/launcher.png" width="640" alt="The launcher with Choose Game Folder, Play and Settings">

- **No JIT.** The game code is translated ahead of time on your Mac.
- **iOS 18.0 or later.**
- **Launcher** that checks your game folder and names the file that is missing or wrong.
- **Controls:** touch controls you can move, or a game controller.

> This repository has no game, no game code and no IPA. You build the app on a Mac from a dump of your own copy.

## Status

| Device | Result |
|---|---|
| Mac with Apple silicon, through PlayCover | Starts, loads and plays the opening cinematic. Gameplay has not been tested |
| iPhone and iPad | Not tested |

The game needs several gigabytes of memory, so it may not fit on an iPhone. Settings has an **iPhone check** that measures this.

## Supported game

The base game, version **1.00**, title ID `CUSA00552` or `CUSA00557`. An app works only with the title ID it was built from.

The folder must be a readable dump of your own copy with `eboot.bin`, `data.psarc`, `build`, `sce_module` and `sce_sys`. PKG files and encrypted dumps are not supported, and this project has no tools to open them.

## Build

You need a Mac with Apple silicon, Xcode with the iOS 18 SDK or later, CMake, Ninja, Go 1.26 or later and Python 3.

```sh
git clone https://github.com/PortLibrary/TLOU-iOS.git
cd TLOU-iOS
scripts/setup.sh        # downloads the engine source and adds this port's changes
scripts/build-libs.sh   # builds FFmpeg, FreeType, the shader compiler and the engine
app/runtime/build-game.sh "/path/to/your/game folder"
```

The IPA lands in `app/out/`. Install it with your usual sideloading tool. It contains compiled game code, so keep it for yourself.

To build only the launcher and engine, without a game, run `bash app/build.sh device`. **Play** stays off in that build.

## Play

1. Copy the game folder to your device, open the app and tap **Choose Game Folder**. The app checks the folder and imports it.
2. Tap **PLAY**.

## Changes to the engine

`patches/engine.patch` holds the iOS port of the runtime: the screen, audio session, touch input, dialogs and networking. It also fixes two problems seen in PlayCover:

- Audio could block forever while starting, so the first picture never appeared.
- Some shaders failed to compile because iOS has no shader logging.

## Tests

```sh
scripts/check.sh   # folder, title and touch checks, with made-up files
```

`qa/project.yml` (XcodeGen) has a simulator test for the launcher's buttons and messages.

## Credits

- [Liawyer/TLOU-Remastered-Mac](https://github.com/Liawyer/TLOU-Remastered-Mac): the Mac port and PS4Recomp fork this builds on
- [shadPS4](https://github.com/shadps4-emu/shadPS4): code used by the engine
- FFmpeg and FreeType

Released under the GNU General Public License, version 2. See [LICENSE](LICENSE).

Not affiliated with or endorsed by Sony Interactive Entertainment or Naughty Dog. All names belong to their owners.
