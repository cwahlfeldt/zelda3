# The game and SDL2 for the Android app. Gradle calls this (android/app/build.gradle.kts).
cmake_minimum_required(VERSION 3.22)
project(zelda3 C CXX)

get_filename_component(REPO "${CMAKE_CURRENT_SOURCE_DIR}/../../../../.." ABSOLUTE)

set(SDL_STATIC OFF)
set(SDL_TEST OFF)
add_subdirectory("${SDL_DIR}" SDL2)

# The Makefile's sources and flags. The Mac's `make` keeps the asserts, so this does too.
set(CMAKE_C_FLAGS_RELWITHDEBINFO "-O2 -g")
file(GLOB GAME CONFIGURE_DEPENDS "${REPO}/src/*.c" "${REPO}/snes/*.c")
add_library(main SHARED host.c ${GAME}
  "${REPO}/third_party/gl_core/gl_core_3_1.c"
  "${REPO}/third_party/opus-1.3.1-stripped/opus_decoder_amalgam.c")
target_include_directories(main PRIVATE "${REPO}")
target_compile_definitions(main PRIVATE ZELDA3_MAIN=zelda3_main SYSTEM_VOLUME_MIXER_AVAILABLE=0)
# A plain char has a sign on a Mac and a PC, but not on Android.
target_compile_options(main PRIVATE -fsigned-char -Werror)
target_link_libraries(main PRIVATE SDL2::SDL2 log m)
