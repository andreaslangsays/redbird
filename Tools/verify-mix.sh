#!/bin/sh
set -eu
RB_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
mkdir -p "$RB_ROOT/.build/mix-checks"
"$RB_ROOT/Tools/build-openrb.sh"
xcrun clang++ -O3 -std=c++17 -I "$RB_ROOT/Sources/RedbirdNativeEngine/include" "$RB_ROOT/Tools/NativeMixProbe/main.cpp" "$RB_ROOT/.build/openrb/libredbird_openrb.a" -o "$RB_ROOT/.build/mix-checks/probe"
"$RB_ROOT/.build/mix-checks/probe"
