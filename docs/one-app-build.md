# The one-app build (macOS)

`Zelda3.app` is the game with its settings in one program, as the iPad app is (`docs/ipad-build.md`). It opens straight into the game. A player needs only the app and their own US ROM. The app needs no Homebrew, no Python and no game folder.

## What is in the app

- `Contents/MacOS/Zelda3Launcher`: the one program and the one process: the game and SDL2, with the settings in SwiftUI. (The program and the bundle ID keep their names from the launcher that the app was before, so the app keeps its iCloud folder.)
- `Contents/Resources/zelda3.ini`: the default settings (the template).
- `Contents/Resources/shaders`: the shader of the 3D look (`docs/modern-features.md`).
- `Contents/Resources/zelda3.sfc`: only in an app from `build-app.sh --rom <file>`. Such an app never asks for a ROM. It is for its owner only: never give it to anybody, and never commit it.

The program is universal (arm64 and x86_64) and runs on macOS 15 and later. It links only system libraries. On a Mac with the team's "Apple Development" identity, Xcode signs the app for the team, so the app can keep the saves in iCloud (`docs/icloud-saves.md`). Else the app has an ad-hoc signature. Both are enough on the Mac that built it. Another Mac needs a Developer ID signature and notarization, which are not set up.

## Build it

1. Run `launcher/build-app.sh`. For your own use, `launcher/build-app.sh --rom <your ROM>` puts your ROM in the app.
2. The script runs `tools/macos/build-sdl2.sh`. It builds SDL2 2.32.10 as a static universal library in `build/sdl2`. It uses `build/deps/SDL2-2.32.10.tar.gz`, downloads it when it is missing, and checks its SHA-256. It skips the build when that version is already built.
3. The script runs `tools/macos/build-game.sh`. It builds the game as the static library `build/universal/libzelda3.a` from a fresh copy of the sources, so the objects of a normal `make` stay as they are. The game's `main` has the name `zelda3_main` in it (`ZELDA3_MAIN` in `src/main.c`), and `ZELDA3_MAC_APP` turns on the settings over the game.
4. The script builds the app's program for both architectures with the game inside: `-Xcc -DGAME_INSIDE` turns on the way into the game (`launcher/Sources/GameMode`), and `-Xlinker` flags add the game library and what SDL2 needs. A plain `swift build` or `swift test` needs none of this: it makes a program with no game inside, which only says so.
5. The script puts everything in `launcher/build/Zelda3.app`. It fails when the program needs a library outside the system, or a macOS newer than 15. Then it signs the app ad hoc.
6. With an "Apple Development" identity on the Mac, the script lets Xcode sign the app for the team (`launcher/Zelda3Launcher.xcodeproj`, log in `build/mac/sign.log`) and takes Xcode's copy. `launcher/build-app.sh --adhoc` leaves this step out.

`build/` is git-ignored.

Pass extra compiler flags to `make` in `CC`, never in `CFLAGS` on the command line. A command-line `CFLAGS` drops the Makefile's `-I .` and the SDL flags.

## Where the app finds the game

`GameApp.findFolder` looks in this order:

1. A source folder above the app (`GameInstall.sourceFolder`). The app in `launcher/build` uses the repo, with the saves and the settings there.
2. The app's own folder, `~/Library/Application Support/Zelda3` (`GameInstall.bundled`): `zelda3.ini`, `zelda3.user.ini`, `zelda3.sfc`, `zelda3_assets.dat`, `shaders/` and `saves/`.

When an app that used a source folder moves to another place, its first start there copies the saves, the settings and the sprites from the source folder (`GameInstall.bringAlong`). The source folder keeps its files.

The game reads its settings, shaders, assets and saves from its current folder. So at start the app copies its `zelda3.ini` and its shaders into its own folder (`GameInstall.prepare`). A copy that differs, from an older app, is replaced. To change a shader, save it in `shaders` under a new name and choose it in Advanced, Graphics. The app never writes `zelda3.ini`; the player's settings go in `zelda3.user.ini`.

## What happens at a start

`GameApp.run` (`launcher/Sources/Zelda3Launcher/GameApp.swift`) does this on the main thread:

1. It makes `NSApplication` with the app's own menus, before SDL2 can make its own. Nothing calls `NSApplication.run`: SDL2 runs the events while the game plays, and `GameApp.pump` runs them while a window of the app's own shows.
2. It gets the game's folder ready (above).
3. With no game data and no ROM in the folder, it takes the ROM inside the app (`build-app.sh --rom`). With none there, it asks for one (`SetupView`). `RomCheck` checks the SHA-1; a 512-byte copier header is allowed. This is the only screen before the game, and it shows once.
4. `SettingsStore.prepareForGame`: with no `zelda3.user.ini`, it writes one with the Modern style, full screen and the 3D look. On a screen of 100 Hz or more it also turns on 120 frames a second, once: a file that has the key `FrameRate` keeps its value.
5. It syncs the saves with iCloud and waits for that, up to 10 seconds.
6. It calls the game's `main` (`GameMode_Run`). The game makes `zelda3_assets.dat` from the ROM when it is missing, in less than a second.
7. When the game ends, the saves sync again and the app quits.

## The settings over the game

The player opens them with Cmd+comma, the menu Zelda3 > Settings, or the Settings entry of the modern start menu. The game's loop asks `Host_WantsSettings` each frame and calls `Host_Settings` to show them, as on the iPad, so the game stands still. Done, Escape or a click on the game closes them.

After a change the game starts again in the same process, with its state kept (`Zelda3_StartsAgain`). It keeps its window when the kind of window stays the same. The settings are `NSHostingController`s in a `PanelWindow`, which can show over a game in full screen.

## The asset extractor

The game makes `zelda3_assets.dat` itself (`src/extract.c`, `src/extract_dungeon.c`, `src/extract_overworld.c`, `src/extract_text.c`):

- `zelda3 --extract-assets [rom]` writes `zelda3_assets.dat` in the current folder and quits. The ROM defaults to `zelda3.sfc`.
- When `zelda3_assets.dat` is missing at start and `zelda3.sfc` is there, the game makes the file first.
- `make` makes the file with the new game when it is missing.

The extractor makes the same file, byte for byte, as `assets/restool.py --extract-from-rom` (683,888 bytes, 165 assets). The Python tool extracts the ROM to text and images, then compiles them back. For the one supported ROM, most of those round trips give back the ROM's own bytes. So the C code copies those tables, and rebuilds only what the round trip changes: the room and sprite lists, the overworld tables, the dialogue and the sound bank ranges.

The extractor checks the ROM's SHA-256 and checks the asset names against `kAssets_Sig` in `src/assets.h`. When the Python tool or the asset list changes, build both and compare the files with `cmp`.

## Test it from a clean folder

1. Copy the app out of the repo: `ditto launcher/build/Zelda3.app <scratch>/Zelda3.app`.
2. Run its `Contents/MacOS/Zelda3Launcher` with these options:
   - `--data-folder <path>`: the game's files go there, not in Application Support.
   - `--folder <path>`: opens another source folder.
   - `--rom <file>`: takes this ROM when the folder has none, as if it were inside the app.
   - `--snapshot <folder>`: saves PNGs of the settings and quits. With no ROM it saves the screen that asks for one.
   - `--change <Section.Key=Value>`, any number of times: opens the settings over the game, changes that setting and closes them, 3 seconds after each start.
   - `--sync`: lets a test sync with iCloud. With any option above and without this one, the app does not sync.
3. Compare the new `zelda3_assets.dat` with a known-good one (`cmp`).
4. End the app with SIGTERM for a normal quit, with its autosave.

A plain start uses the player's own saves, and syncs them. An ad-hoc signature does not stop that: such an app can still reach iCloud Drive.

An app that a terminal starts does not get the focus, so a window of the game gets no keys. Start it with `open -n <app> --args …` for a test with keys.

To check the game logic of the universal build, link `tools/headless.c` against the objects in `build/universal` (with `build/sdl2/bin` first in `PATH`). Then run the classic checks with `arch -arm64` and `arch -x86_64`.

## Limits

- The ad-hoc signature works only on the Mac that built the app, and the team's development signature only on the Macs that the team's profile names. Gatekeeper blocks the app on other Macs.
- The Windows project (`zelda3.vcxproj`) lists the extractor and our other newer source files, but nobody built it yet.
