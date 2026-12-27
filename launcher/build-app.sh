#!/bin/zsh
# Builds build/Zelda3.app, for Apple silicon and Intel, macOS 15 and later. The app opens
# straight into the game, and shows its settings over the game. It needs no Homebrew, no
# Python and no game folder: it asks for the ROM once and keeps the game's files in
# ~/Library/Application Support/Zelda3.
#
#   ./build-app.sh [--adhoc] [--rom <file>]
#
# --rom puts your ROM in the app, which then never asks for one. Such an app is for you only:
# do not give it to anybody.
# --adhoc signs with no developer identity. Such an app has no CloudKit, so it does not sync
# with the Apple TV. It can still sync the saves through iCloud Drive.
#
# Inside the zelda3 repo (launcher/build), the app uses the repo as its game folder
# instead, so `make` builds stay in use during development.
set -euo pipefail

adhoc= rom=
while (( $# )); do
  case "$1" in
    --adhoc) adhoc=1 ;;
    --rom) rom="${${2:?--rom needs a file}:A}"; shift ;;
    *) echo "usage: $0 [--adhoc] [--rom <file>]" >&2; exit 2 ;;
  esac
  shift
done
cd "${0:A:h}"

# The same check as the app's own (RomCheck.swift). Some copies have 512 more bytes in front.
if [[ -n "$rom" ]]; then
  if [[ ! -r "$rom" ]]; then echo "error: cannot read $rom" >&2; exit 1; fi
  extra=$(( $(stat -f %z "$rom") % 1024 ))
  sha1="$(tail -c +$(( extra + 1 )) "$rom" | shasum | cut -d ' ' -f 1)"
  if [[ "$sha1" != 6d4f10a8b10e10dbe624cb23cf03b88bb8252973 ]]; then
    echo "error: $rom is not the US version (SHA-1 $sha1)" >&2
    exit 1
  fi
fi

# SwiftUI's macros need a full Xcode. Use one when the active tools are the Command Line Tools.
if [[ -z "${DEVELOPER_DIR:-}" && "$(xcode-select -p)" == /Library/Developer/CommandLineTools ]]; then
  for xcode in /Applications/Xcode.app /Applications/Xcode-beta.app; do
    if [[ -d "$xcode" ]]; then export DEVELOPER_DIR="$xcode/Contents/Developer"; break; fi
  done
fi

# The game as a library, and SDL2 (tools/macos/build-game.sh).
../tools/macos/build-game.sh

# GAME_INSIDE turns on the way into the game (Sources/GameMode), which also reads the
# controllers with SDL2 for the settings. The linker gets the game and what SDL2 needs: sdl2-config's -Wl,a,b becomes the linker's own a b.
flags=(-Xcc -DGAME_INSIDE -Xcc "-I${PWD:h}/build/sdl2/include/SDL2" -Xlinker "${PWD:h}/build/universal/libzelda3.a")
for flag in $(../build/sdl2/bin/sdl2-config --static-libs); do
  for part in ${(s:,:)${flag#-Wl,}}; do flags+=(-Xlinker "$part"); done
done
swift build -c release --product Zelda3Launcher --arch arm64 --arch x86_64 $flags
bin="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Zelda3Launcher"

app="build/Zelda3.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/Zelda3Launcher"
# The debug map names each object file with the full path of this Mac's build folder.
strip -S "$app/Contents/MacOS/Zelda3Launcher"
cp ../zelda3.ini "$app/Contents/Resources/zelda3.ini"
cp -R ../shaders "$app/Contents/Resources/shaders"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
# The licenses of zelda3, LakeSnes and Opus ask for their text beside a copy of the program.
cp ../LICENSE.txt "$app/Contents/Resources/LICENSE.txt"
if [[ -n "$rom" ]]; then cp "$rom" "$app/Contents/Resources/zelda3.sfc"; fi

# The app must run on a Mac with no Homebrew, on macOS 15.
program="$app/Contents/MacOS/Zelda3Launcher"
archs="$(lipo -archs "$program")"
if [[ "$archs" != "x86_64 arm64" && "$archs" != "arm64 x86_64" ]]; then
  echo "error: $program has architectures '$archs'" >&2
  exit 1
fi
if otool -L "$program" | tail -n +2 | grep -v -E '^\s+(/usr/lib/|/System/Library/)' | grep -q -v ':$'; then
  echo "error: $program links a library outside the system:" >&2
  otool -L "$program" >&2
  exit 1
fi
if vtool -show-build "$program" | grep minos | grep -q -v ' 15.0$'; then
  echo "error: $program needs a newer macOS than 15.0" >&2
  exit 1
fi

# An ad-hoc signature, enough to run on this Mac.
codesign --force --sign - "$app"

# iCloud needs a signature of the Apple developer team with a provisioning profile. Xcode
# makes both: Zelda3Launcher.xcodeproj has one step, which copies the app made here, and
# Xcode signs the copy. `clean` is needed: Xcode does not sign again when only that step
# has new work. With --adhoc, or with no developer identity on this Mac, the app keeps the
# ad-hoc signature, which has no CloudKit.
signature="ad-hoc signature, no CloudKit"
if [[ -z "$adhoc" ]] && security find-identity -v -p codesigning | grep -q '"Apple Development: '; then
  derived="${PWD:h}/build/mac/DerivedData"
  mkdir -p "$derived"
  if ! xcodebuild -project Zelda3Launcher.xcodeproj -scheme Zelda3 -configuration Release \
      -derivedDataPath "$derived" -allowProvisioningUpdates -allowProvisioningDeviceRegistration clean build \
      > "${PWD:h}/build/mac/sign.log" 2>&1; then
    grep -E "error:|BUILD" "${PWD:h}/build/mac/sign.log" >&2
    echo "error: Xcode could not sign the app (build/mac/sign.log). For a build with no CloudKit: $0 --adhoc" >&2
    exit 1
  fi
  rm -rf "$app"
  ditto "$derived/Build/Products/Release/Zelda3.app" "$app"
  signature="signed for the team, with iCloud"
fi
codesign --verify --strict "$app"
echo "Built $PWD/$app ($archs; $signature)"
if [[ -n "$rom" ]]; then echo "Your ROM is inside this app. Keep it to yourself."; fi
