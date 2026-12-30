# The Last of Us Remastered for iOS

Work in progress. The PS4 version of The Last of Us Remastered, recompiled to native ARM64 and drawn with Metal on iPhone and iPad. By [PortLibrary.com](https://portlibrary.com).

<img src="docs/launcher.png" width="640" alt="The launcher with Select Folder, Play and Settings">

- **One app for everyone.** It holds no game code. It translates the game from your own folder, on your device, the first time you press **PLAY**.
- **JIT is needed** on iPhone and iPad to run the translated code. On iOS 27 and later the app turns it on by itself after a one-time setup; on older versions use StikDebug. A build made from your own copy on a Mac does not need it.
- **iOS 18.0 or later.**
- **Launcher** that finds the game in any folder you choose, shows which folder is loaded and lists every file it needs.
- **Graphics presets** Low, Balanced and High, for weaker and stronger devices.
- **FPS counter:** a small one in the corner, if you want it. Green, amber or red shows how close the game is to its frame rate.
- **Controls:** touch controls you can move, or a game controller. The buttons hide after 5 seconds without a touch, and a touch brings them back. You can turn this off in **Settings > Controller**.

**[Download the IPA](https://github.com/PortLibrary/TLOU-iOS/releases/latest)**, or build it yourself as shown below.

> Neither this repository nor the IPA has the game or any of its code. You need a dump of your own copy.

## Status

| Device | Result |
|---|---|
| Mac, build made from a game copy | Starts, loads and plays the opening cinematic in PlayCover. Gameplay has not been tested |
| Mac, translation in the app | A small homebrew program is translated in the app and runs, also when padded to 422 MB of code. The Last of Us has not been confirmed this way |
| iPhone 17 Pro | Version 0.9.2 starts the game with JIT. Menus and videos are smooth, the 3D world drops to 15 to 23 FPS in heavy scenes. Memory use reached 2.8 GB. The story has not been played through |
| Other iPhones and iPads | Not tested |

Version 0.9.3 does about 15% less processor work per frame in a load test on a Mac. The gain on an iPhone has not been measured yet.

Version 0.9.4 adds a **540p** resolution. In a made-up load test on a Mac it cut the graphics work from 31 to 13 ms per frame. It has not been tried with the game on an iPhone yet: some effects may look wrong, and because the processor is busy too, the frame rate will rise by less than that.

The game needs several gigabytes of memory, so it may not fit on devices with less than the 12 GB of the iPhone 17 Pro. It also needs 6 GB of address space in one piece; a special layout for the little that a free signing account gives has only been tested on a Mac. Settings has an **iPhone check** that measures both.

## Supported game

The full game, version **1.00**. The same app takes every release:

| Title ID | Region |
|---|---|
| `CUSA00552` | USA |
| `CUSA00556`, `CUSA00557` | Europe |
| `CUSA00559` | Asia |
| `CUSA00554` | Japan |

The launcher accepts all five, but `CUSA00554`, `CUSA00556` and `CUSA00559` have not been tested. *Left Behind* sold on its own (`CUSA00553`, `CUSA00555`, `CUSA00558`, `CUSA00560`) is not the full game and does not work.

The folder must be a readable dump of your own copy with `eboot.bin`, `data.psarc`, `build`, `sce_module` and `sce_sys`. PKG files and encrypted dumps are not supported, and this project has no tools to open them.

## Build

You need a Mac with Apple silicon, Xcode with the iOS 18 SDK or later, CMake, Ninja, Go 1.26 or later, Python 3, and Rust through rustup with the targets `aarch64-apple-ios` and `aarch64-apple-ios-sim`.

```sh
git clone https://github.com/PortLibrary/TLOU-iOS.git
cd TLOU-iOS
scripts/setup.sh        # downloads the engine source and adds this port's changes
scripts/build-libs.sh   # builds FFmpeg, FreeType, the shader compiler and the engine
scripts/build-jit.sh    # builds the pairing library and downloads StikJIT
bash app/build.sh device
```

The IPA lands in `app/out/`. Install it with your usual sideloading tool, signed with a development certificate so that JIT can be enabled. This also goes for the IPA from Releases. Keep the app extension (**JITHelper**) when your tool asks about extensions: it turns JIT on.

### Without JIT

`app/runtime/build-game.sh "/path/to/your/game folder"` translates your copy on the Mac and builds an app that needs no JIT. That app works only with the title ID it was built from, and it contains compiled game code, so keep it for yourself.

## Play

1. Put the game folder on your device, open the app and tap **Select Folder**. Any folder that holds the game will do: the app finds the game, checks it and uses it where it is, without copying it. It remembers the folder.
2. Tap **PLAY**. The first time, the app prepares the game and shows the progress. The result is kept, so later starts skip this.
3. On iPhone or iPad the game needs JIT. The game starts by itself once JIT is on.

### JIT on iOS 27 and later

The app turns JIT on by itself after a one-time setup in **Settings › JIT**, without a computer:

1. **Pair with this device.** Tap **Pair**, then open the iPhone's Settings › Privacy & Security › Developer Mode, tap "Pair with The Last of Us" and type the code the app shows. The pairing stays in the Keychain of this device.
2. **Clash Mi.** iOS lets an app reach its own device's JIT service only through a VPN. The app helps you to add a small profile to the free app Clash Mi, which sends one local address back to the device.
3. **Check** tests both steps.

After that, **PLAY** turns JIT on. This works on an iPhone 17 Pro. On older versions of iOS, or without the setup, enable JIT with StikDebug.

**Folder details** shows the loaded folder, its files and, when **PLAY** is off, the reason.

## Graphics

**Settings > Graphics** starts at the preset that fits the device's memory. Changes apply the next time you press **PLAY**.

| | Low | Balanced | High |
|---|---|---|---|
| Frame rate | 30 FPS | 60 FPS | 60 FPS |
| Resolution | 540p | 1080p | 1080p |
| MetalFX upscaling | Off | Off | On |
| Texture filtering | Off | 4x at most | The game's own |
| Texture size | Half | Half | Full |
| Graphics memory | Save | Save | Normal |
| Console mode | PS4 | PS4 | PS4 |

540p is experimental. It draws a quarter of the pixels and looks softer. The game itself still works at 1080p, and the engine keeps its screen-size pictures at half the width and height. If something looks wrong, set **Resolution** to 1080p. Devices with 8 GB of memory start at Low, so at 540p.

## Changes to the engine

`patches/engine.patch` holds the iOS port of the runtime: the screen, audio session, touch input, dialogs and networking. It adds a frame rate limit (`PS4_FPS_LIMIT`), a texture filtering limit (`PS4_MAX_ANISO`) and the 540p mode (`PS4_GNM_HALF_TARGETS`). The translator can now run inside the app: `pkg/a64asm` assembles the translated code without a compiler, `pkg/translate` ties the steps together, and `recomp_program.c` loads the result, up to 1 GB of code. It also fixes two problems seen in PlayCover:

- Audio could block forever while starting, so the first picture never appeared.
- Some shaders failed to compile because iOS has no shader logging.

Texture sampling called an iOS 26 function on every version, which would have stopped the app on iOS 18. That is fixed too, but not tested on an iPhone.

## Tests

```sh
scripts/check.sh   # folder, title and touch checks, with made-up files
```

In `upstream/mac`, `go test ./...` runs the engine's tests. They compare the assembler with 3,096 instructions assembled by clang, and assemble what the translator writes for random x86-64 code.

`qa/project.yml` (XcodeGen) has simulator tests for the launcher: buttons, messages, graphics presets, FPS counter, the JIT setup and the process that turns JIT on, there with a made-up StikJIT. `cargo test` in `pairing` pairs the library with a made-up iPhone.

## Credits

- [Liawyer/TLOU-Remastered-Mac](https://github.com/Liawyer/TLOU-Remastered-Mac): the Mac port and PS4Recomp fork this builds on
- [shadPS4](https://github.com/shadps4-emu/shadPS4): code used by the engine
- [bbcpu](https://github.com/nekodesusan-prog/bbcpu): how code is made executable on iOS, adapted from its GPL-2.0-or-later source
- [StikJIT](https://github.com/StikDebug/StikJIT): the debugger protocol for JIT on newer devices, and the framework that turns JIT on (MPL-2.0)
- [idevice](https://github.com/jkcoxson/idevice): the pairing protocol (MIT)
- FFmpeg and FreeType

Released under the GNU General Public License, version 2 or later. See [LICENSE](LICENSE). The licences of the libraries for pairing and JIT are in `app/licenses`; some are Apache-2.0, so an app built with them is under version 3 as a whole.

Not affiliated with or endorsed by Sony Interactive Entertainment or Naughty Dog. All names belong to their owners.
