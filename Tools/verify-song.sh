#!/bin/sh
set -eu
RB_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
RB_BUILD="$RB_ROOT/.build/song-checks"
mkdir -p "$RB_BUILD"
# Interposing records must live in an inserted image; records in the main
# executable do not observe C heap calls on current macOS.
xcrun clang++ -O3 -std=c++17 -Wall -Wextra -Werror -dynamiclib \
  -DREDBIRD_SONG_HEAP_GUARD \
  -I "$RB_ROOT/Sources/RedbirdNativeEngine/include" \
  "$RB_ROOT/Tools/NativeSongProbe/main.cpp" \
  -Wl,-install_name,@rpath/libSongHeapGuard.dylib -o "$RB_BUILD/libSongHeapGuard.dylib"
xcrun clang++ -O3 -std=c++17 -Wall -Wextra -Werror -dynamiclib \
  -I "$RB_ROOT/Sources/RedbirdNativeEngine/include" \
  "$RB_ROOT/Sources/RedbirdNativeEngine/src/SongTimeline.cpp" \
  -Wl,-install_name,@rpath/libSongTimeline.dylib -o "$RB_BUILD/libSongTimeline.dylib"
xcrun clang++ -O3 -std=c++17 -Wall -Wextra -Werror \
  -I "$RB_ROOT/Sources/RedbirdNativeEngine/include" \
  "$RB_ROOT/Tools/NativeSongProbe/main.cpp" \
  -L "$RB_BUILD" -lSongTimeline -lSongHeapGuard -Wl,-rpath,@loader_path \
  -o "$RB_BUILD/probe"
DYLD_INSERT_LIBRARIES="$RB_BUILD/libSongHeapGuard.dylib" "$RB_BUILD/probe"
