# The Android build

`android/` builds the game for Android phones and tablets: Android 8 or later, 64-bit ARM. It has the game with on-screen controls, a controller or a keyboard, the 3D look, a save when the player leaves the game, and a settings screen over the game.

Tested in the Android 16 emulator. On a Galaxy S25 Ultra (Android 17) it installs and starts.

## Build it

You need Java 17 or later and the Android SDK. Android Studio brings both.

- `tools/android/build.sh` builds `android/app/build/outputs/apk/release/app-release.apk`. This app asks for the ROM at the first start.
- `tools/android/build.sh --rom zelda3.sfc` builds `zelda3-with-rom.apk` in the same folder, with your ROM inside. It starts the game at once. It is for your own phone: do not give it to others.
- `tools/android/build.sh :app:testDebugUnitTest` runs the tests of the settings code.

The script gets SDL2, the release that the Apple builds use, into `build/sdl2-android`. Gradle gets the NDK and CMake itself when the SDK's license is accepted.

## Install it

- With a cable: turn on USB debugging in the phone's Developer options, connect it, accept the question on the phone, then run `adb install -r <the APK>`.
- With no cable: copy the APK to the phone and open it. Android asks if the app that opens it may install apps. On a Samsung, Auto Blocker (Settings, Security and privacy) can refuse it.

An update keeps the saves. Removing the app deletes them. The app is signed with the debug key of the computer that built it, so an update must come from the same computer.

## How it works

- `StartActivity` checks for the game's data and the ROM. With neither it installs the ROM of the app, or asks for one (`GameFolder`, with the same SHA-1 check as the Mac app).
- `GameActivity` extends SDL2's activity. The game runs on SDL2's thread, and the app's views lie over its picture. `cpp/host.c` has the `Host_` functions of the iPad app (`ios/Zelda3/Host.h`).
- The game has a process of its own (`:game`), which ends with the activity, because the game keeps its state in globals. `configChanges="allKnown"` keeps the activity when the wallpaper, the font size or the camera cutout changes.
- After a change of the settings the game starts again in the same process, as on the iPad. A lost OpenGL context does the same.
- The game saves slot 0 when the app goes to the background, and loads it at the next start.
- The settings screen reads `assets/settings.json`, made from the schema in `launcher/`. After a change to the schema or the styles: `cd launcher && UPDATE_ANDROID_SETTINGS=1 swift test --filter AndroidSettings`. Without the variable the test fails when the file is old.
- The first setup sets the Modern style and turns on the 3D look.
- With `FrameRate = 120` the app asks the system for 120 pictures a second (`askFor120` in `GameActivity.kt`), because Android can keep a game at 60. The request must be of the default kind: the fixed kind, for video, does not raise the screen's rate. In the emulator, start it with `-vsync-rate 120`.
- The zoomed-out view of the Modern style has the shape of the phone's screen and fills it. The title, the file select, the maps and the menus are 2:1 at the most, so they have narrow bars on a longer screen (`docs/ipad-build.md`).
- On-screen controls on Automatic hide while a controller is connected. The app decides that itself (`hasController`): SDL2 also takes a keyboard with arrow keys for a controller.

## Not in the Android app

- The saves, the music pack and the character sprites in iCloud.
- Orchestral music and character sprites.
- Vibration of the phone. A controller vibrates if it can.
