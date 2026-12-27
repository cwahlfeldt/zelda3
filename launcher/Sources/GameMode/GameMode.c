#include "GameMode.h"
#include <stddef.h>

#ifdef GAME_INSIDE
#include <SDL.h>

// src/main.c
int zelda3_main(int argc, char **argv);
void Zelda3_Autosave(bool load);
bool Zelda3_StartsAgain(void);

bool GameMode_IsInside(void) { return true; }

int GameMode_Run(void) {
  char *args[] = { "zelda3", NULL };
  int result;
  do
    result = zelda3_main(1, args);
  while (result == 0 && Zelda3_StartsAgain());
  return result;
}

void GameMode_Quit(void) {
  SDL_Event quit = { .type = SDL_QUIT };
  SDL_PushEvent(&quit);
}

void GameMode_LoadSaves(void) {
  Zelda3_Autosave(true);
}

void GameMode_DropPresses(void) {
  // The releases stay: a key that was down before the settings is up now.
  SDL_FlushEvent(SDL_KEYDOWN);
  SDL_FlushEvent(SDL_CONTROLLERBUTTONDOWN);
}

const char *GameMode_PadButton(void) {
  // In the order of SDL_GameControllerButton and SDL_GameControllerAxis.
  static const char *const kButtons[] = { "A", "B", "X", "Y", "Back", "Guide", "Start", "L3", "R3", "Lb", "Rb",
                                          "DpadUp", "DpadDown", "DpadLeft", "DpadRight" };
  static const char *const kAxes[SDL_CONTROLLER_AXIS_MAX] = { "Stick", "Stick", NULL, NULL, "L2", "R2" };
  const char *name = NULL;
  SDL_GameControllerUpdate();
  for (int i = 0; i < SDL_NumJoysticks(); i++) {
    // The game opens a new controller in its loop, which stands still now.
    SDL_GameController *pad = SDL_GameControllerFromInstanceID(SDL_JoystickGetDeviceInstanceID(i));
    if (!pad && !(pad = SDL_IsGameController(i) ? SDL_GameControllerOpen(i) : NULL))
      continue;
    if (!name)
      name = "";
    for (int b = 0; b < SDL_arraysize(kButtons); b++)
      if (SDL_GameControllerGetButton(pad, b))
        return kButtons[b];
    // The game takes an axis from this point on (HandleGamepadAxisInput in src/main.c).
    for (int a = 0; a < SDL_CONTROLLER_AXIS_MAX; a++)
      if (kAxes[a] && SDL_abs(SDL_GameControllerGetAxis(pad, a)) >= 16000)
        name = kAxes[a];
  }
  return name;
}
#else
bool GameMode_IsInside(void) { return false; }
int GameMode_Run(void) { return 1; }
void GameMode_Quit(void) {}
void GameMode_LoadSaves(void) {}
void GameMode_DropPresses(void) {}
const char *GameMode_PadButton(void) { return NULL; }
#endif
