// The start of the game in the Android app, and what the game asks the app. The other side is
// GameActivity.kt. ios/Zelda3/Host.h says what each Host_ function does.
//
// The game runs on SDL2's thread, and the app's views run on the main thread. So the views leave
// the buttons and the insets here, and the game takes them in its loop.
#include <SDL.h>
#include <android/log.h>
#include <jni.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <unistd.h>

// The game: src/main.c.
int zelda3_main(int argc, char **argv);
void Zelda3_Autosave(bool load);
bool Zelda3_StartsAgain(void);

// |g_pressed|: the buttons that went down since the game's last frame. A short tap can end before it.
static atomic_int g_held, g_pressed;
static atomic_bool g_wants_settings;
static _Atomic float g_side_insets[2];

JNIEXPORT void JNICALL Java_com_tenneytech_zelda3_GameActivity_nativeTouchButtons(JNIEnv *env, jobject self, jint held) {
  atomic_store(&g_held, held);
  atomic_fetch_or(&g_pressed, held);
}

JNIEXPORT void JNICALL Java_com_tenneytech_zelda3_GameActivity_nativeWantSettings(JNIEnv *env, jobject self) {
  atomic_store(&g_wants_settings, true);
}

JNIEXPORT void JNICALL Java_com_tenneytech_zelda3_GameActivity_nativeSideInsets(JNIEnv *env, jobject self, jfloat left, jfloat right) {
  atomic_store(&g_side_insets[0], left);
  atomic_store(&g_side_insets[1], right);
}

bool Host_WantsSettings(void) {
  return atomic_exchange(&g_wants_settings, false);
}

// Calls a method of the game's activity.
static bool CallActivity(const char *name, const char *signature, bool argument) {
  JNIEnv *env = SDL_AndroidGetJNIEnv();
  jobject activity = SDL_AndroidGetActivity();
  if (!activity)
    return false;
  jclass type = (*env)->GetObjectClass(env, activity);
  jmethodID method = (*env)->GetMethodID(env, type, name, signature);
  bool result = (*env)->CallBooleanMethod(env, activity, method, (jboolean)argument);
  (*env)->DeleteLocalRef(env, type);
  (*env)->DeleteLocalRef(env, activity);
  return result;
}

bool Host_Settings(void) {
  // Android can end the app under the settings screen, while the game waits here.
  Zelda3_Autosave(false);
  return CallActivity("showSettings", "(Z)Z", true);
}

bool Host_AskFor120(bool on) {
  return CallActivity("askFor120", "(Z)Z", on);
}

int Host_TouchButtons(void) {
  return atomic_exchange(&g_pressed, 0) | atomic_load(&g_held);
}

void Host_SideInsets(float insets[2]) {
  insets[0] = atomic_load(&g_side_insets[0]);
  insets[1] = atomic_load(&g_side_insets[1]);
}

// Android drops what a program prints. This thread puts it in the system's log, with the tag zelda3.
static void *CopyOutputToLog(void *file) {
  char line[1024];
  while (fgets(line, sizeof(line), file))
    __android_log_write(ANDROID_LOG_INFO, "zelda3", line);
  return NULL;
}

static void StartLog(void) {
  int ends[2];
  pthread_t thread;
  if (pipe(ends) != 0)
    return;
  setvbuf(stdout, NULL, _IOLBF, 0);
  setvbuf(stderr, NULL, _IOLBF, 0);
  dup2(ends[1], STDOUT_FILENO);
  dup2(ends[1], STDERR_FILENO);
  close(ends[1]);
  if (pthread_create(&thread, NULL, CopyOutputToLog, fdopen(ends[0], "r")) == 0)
    pthread_detach(thread);
}

// SDL.h names it SDL_main, and SDL2's activity calls it.
int main(int argc, char **argv) {
  StartLog();
  // The game reads and writes its files in the current folder. GameFolder.kt fills it.
  const char *folder = SDL_AndroidGetInternalStoragePath();
  if (!folder || chdir(folder) != 0)
    return 1;
  char *args[] = { argv[0], NULL };
  int result;
  // The settings screen ends the game to start it again with the new settings.
  do {
    // SDL_Quit clears the hints. The first one: ios/Zelda3/main.c says why.
    SDL_SetHint(SDL_HINT_GAMECONTROLLER_USE_BUTTON_LABELS, "0");
    SDL_SetHint(SDL_HINT_ACCELEROMETER_AS_JOYSTICK, "0");
    SDL_SetHint(SDL_HINT_ORIENTATIONS, "LandscapeLeft LandscapeRight");
    result = zelda3_main(1, args);
  } while (result == 0 && Zelda3_StartsAgain());
  return result;
}
