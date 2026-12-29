# The Last of Us Remastered for iOS

Work in progress. The PS4 version of The Last of Us Remastered, recompiled to native ARM64 and drawn with Metal on iPhone and iPad. By [PortLibrary.com](https://portlibrary.com).

<img src="docs/launcher.png" width="640" alt="The launcher with the loaded folder, Play and Settings">

- **One app for everyone.** It holds no game code. It translates the game from your own folder, on your device, the first time you press **PLAY**.
- **JIT is needed** on iPhone and iPad to run the translated code, for example with StikDebug. A build made from your own copy on a Mac does not need it.
- **iOS 18.0 or later.**
- **Launcher** that finds the game in any folder you choose, shows which folder is loaded and lists every file it needs.
- **Graphics presets** Low, Balanced and High, for weaker and stronger devices.
- **FPS counter:** a small one in the corner, if you want it. Green, amber or red shows how close the game is to its frame rate.
- **Controls:** touch controls you can move, or a game controller.

> This repository has no game, no game code and no IPA. You need a dump of your own copy.

## Status

| Device | Result |
|---|---|
| Mac, build made from a game copy | Starts, loads and plays the opening cinematic in PlayCover. Gameplay has not been tested |
| Mac, translation in the app | A small homebrew program is translated in the app and runs, also when padded to 422 MB of code. The Last of Us has not been confirmed this way |
| iPhone and iPad | Not tested, JIT included |

The game needs several gigabytes of memory, so it may not fit on an iPhone. Settings has an **iPhone check** that measures this.

## Supported game

The base game, version **1.00**, title ID `CUSA00552` or `CUSA00557`. The same app works with both.

The folder must be a readable dump of your own copy with `eboot.bin`, `data.psarc`, `build`, `sce_module` and `sce_sys`. PKG files and encrypted dumps are not supported, and this project has no tools to open them.

## Build

You need a Mac with Apple silicon, Xcode with the iOS 18 SDK or later, CMake, Ninja, Go 1.26 or later and Python 3.

```sh
git clone https://github.com/PortLibrary/TLOU-iOS.git
cd TLOU-iOS
scripts/setup.sh        # downloads the engine source and adds this port's changes
scripts/build-libs.sh   # builds FFmpeg, FreeType, the shader compiler and the engine
bash app/build.sh device
```

The IPA lands in `app/out/`. Install it with your usual sideloading tool, signed with a development certificate so that JIT can be enabled.

### Without JIT

`app/runtime/build-game.sh "/path/to/your/game folder"` translates your copy on the Mac and builds an app that needs no JIT. That app works only with the title ID it was built from, and it contains compiled game code, so keep it for yourself.

## Play

1. Put the game folder on your device, open the app and tap **Choose Game Folder**. Any folder that holds the game will do: the app finds the game, checks it and uses it where it is, without copying it. It remembers the folder.
2. Tap **PLAY**. The first time, the app prepares the game and shows the progress. The result is kept, so later starts skip this.
3. On iPhone or iPad, enable JIT for the app when it asks. The game starts by itself once JIT is on.

**Folder details** shows the loaded folder, its files and, when **PLAY** is off, the reason.

## Graphics

**Settings > Graphics** starts at the preset that fits the device's memory. Changes apply the next time you press **PLAY**.

| | Low | Balanced | High |
|---|---|---|---|
| Frame rate | 30 FPS | 60 FPS | 60 FPS |
| MetalFX upscaling | Off | Off | On |
| Texture filtering | Off | 4x at most | The game's own |
| Graphics memory | Save | Save | Normal |
| Console mode | PS4 | PS4 | PS4 |

The game always draws at 1080p, also with Low. The gain in the game itself has not been measured yet.

## Changes to the engine

`patches/engine.patch` holds the iOS port of the runtime: the screen, audio session, touch input, dialogs and networking. It adds a frame rate limit (`PS4_FPS_LIMIT`) and a texture filtering limit (`PS4_MAX_ANISO`). The translator can now run inside the app: `pkg/a64asm` assembles the translated code without a compiler, `pkg/translate` ties the steps together, and `recomp_program.c` loads the result, up to 1 GB of code. It also fixes two problems seen in PlayCover:

- Audio could block forever while starting, so the first picture never appeared.
- Some shaders failed to compile because iOS has no shader logging.

Texture sampling called an iOS 26 function on every version, which would have stopped the app on iOS 18. That is fixed too, but not tested on an iPhone.

## Tests

```sh
scripts/check.sh   # folder, title and touch checks, with made-up files
```

In `upstream/mac`, `go test ./...` runs the engine's tests. They compare the assembler with 3,096 instructions assembled by clang, and assemble what the translator writes for random x86-64 code.

`qa/project.yml` (XcodeGen) has a simulator test for the launcher's buttons, messages, graphics presets and FPS counter.

## Credits

- [Liawyer/TLOU-Remastered-Mac](https://github.com/Liawyer/TLOU-Remastered-Mac): the Mac port and PS4Recomp fork this builds on
- [shadPS4](https://github.com/shadps4-emu/shadPS4): code used by the engine
- [bbcpu](https://github.com/nekodesusan-prog/bbcpu): how code is made executable on iOS, adapted from its GPL-2.0-or-later source
- [StikJIT](https://github.com/StikDebug/StikJIT): the debugger protocol for JIT on newer devices
- FFmpeg and FreeType

Released under the GNU General Public License, version 2. See [LICENSE](LICENSE).

Not affiliated with or endorsed by Sony Interactive Entertainment or Naughty Dog. All names belong to their owners.
