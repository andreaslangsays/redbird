#!/bin/sh
set -eu
RB_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
mkdir -p "$RB_ROOT/.build/mixer-checks"
xcrun clang++ -O3 -std=c++17 -I "$RB_ROOT/Sources/RedbirdNativeEngine/include" "$RB_ROOT/Tools/NativeMixerProbe/main.cpp" -o "$RB_ROOT/.build/mixer-checks/probe"
"$RB_ROOT/.build/mixer-checks/probe"
