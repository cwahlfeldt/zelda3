#!/bin/zsh
# Builds the Android app (android/). It gets SDL2 first, the release that the Apple builds use, and
# then runs Gradle with the tasks given (default: assembleRelease).
#
# Needs Java 17 or later and the Android SDK (ANDROID_HOME, or Android Studio's folder). Gradle
# gets the NDK and CMake itself when the SDK's license is accepted.
#
# --rom <file> puts your ROM in the app, so that it starts without asking for it. That app is for
# your own phone only: do not give it to others.
#
# Output: android/app/build/outputs/apk/release/app-release.apk
#         with --rom: android/app/build/outputs/apk/release/zelda3-with-rom.apk
set -euo pipefail
root="${0:A:h:h:h}"
rom=""
if [[ "${1:-}" == --rom ]]; then
  [[ -f "${2:-}" ]] || { echo "usage: tools/android/build.sh --rom <file>" >&2; exit 1; }
  rom="${2:A}"
  shift 2
  (( $# == 0 )) || { echo "--rom builds the release app only" >&2; exit 1; }
fi
source "$root/tools/sdl2-source.sh"

sdl="$root/build/sdl2-android"
if [[ "$(cat "$sdl/version-here" 2>/dev/null)" != "$version" ]]; then
  # A folder of its own: the Apple builds unpack theirs anew each time.
  deps="$root/build/deps/android"
  src="$deps/SDL2-$version"
  SDL2_TARBALL="${SDL2_TARBALL:-$root/build/deps/SDL2-$version.tar.gz}"
  [[ -f "$SDL2_TARBALL" ]] || unset SDL2_TARBALL
  sdl2_source
  rm -rf "$sdl"
  mv "$src" "$sdl"
  echo "$version" > "$sdl/version-here"
fi

export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
cd "$root/android"
tasks=($@)
(( $#tasks )) || tasks=(assembleRelease)
./gradlew $tasks ${rom:+-Prom=$rom}
if [[ -n "$rom" ]]; then
  # A name of its own, so that nobody takes it for the app without a ROM.
  cd app/build/outputs/apk/release
  mv app-release.apk zelda3-with-rom.apk
  echo "$PWD/zelda3-with-rom.apk"
fi
