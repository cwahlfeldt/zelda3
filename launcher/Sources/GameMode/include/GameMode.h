// The game inside the app. build-app.sh links the game into the app's program and defines
// GAME_INSIDE. A plain `swift build` makes an app with no game inside: the unit tests need none.
#include <stdbool.h>

bool GameMode_IsInside(void);
// Runs the game in the current folder, on the main thread, until the player quits. The game asks
// for the settings with Host_WantsSettings and Host_Settings (src/main.c; GameApp.swift has them)
// and starts again in place after a change. Returns the game's exit code.
int GameMode_Run(void);
// Asks the running game to quit, as its window's close button does.
void GameMode_Quit(void);
// The running game loads its saves again: a newer one came from iCloud.
void GameMode_LoadSaves(void);
// After the settings: the game must not get the presses that were for them.
void GameMode_DropPresses(void);
// The controller button that is down, by its name in [GamepadMap]. "Stick" for the left stick, ""
// for none, NULL with no controller. The settings ask while the game stands still.
const char *GameMode_PadButton(void);
