#!/bin/sh
# Build the Release FoundationProbe first; run without concurrent builds/tests.
set -eu
RB_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
RB_PROBE=${1:-"$RB_ROOT/.build/release/RedbirdFoundationProbe"}
RB_ITERATIONS=${2:-2048}
mkdir -p "$RB_ROOT/.build/automation-checks"
xcrun clang++ -std=c++17 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined \
    -I "$RB_ROOT/Sources/RedbirdNativeEngine/include" \
    "$RB_ROOT/Tools/AutomationProbe/runtime.cpp" "$RB_ROOT/Sources/RedbirdNativeEngine/src/AutomationRuntime.cpp" \
    -o "$RB_ROOT/.build/automation-checks/runtime-sanitized"
"$RB_ROOT/.build/automation-checks/runtime-sanitized"
xcrun clang -std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined \
    -I "$RB_ROOT/Sources/RealtimeSupport/include" \
    "$RB_ROOT/Tools/AutomationProbe/feedback.c" "$RB_ROOT/Sources/RealtimeSupport/RealtimeSupport.c" "$RB_ROOT/Sources/RealtimeSupport/RTNoteStorage.c" \
    -o "$RB_ROOT/.build/automation-checks/feedback-sanitized"
"$RB_ROOT/.build/automation-checks/feedback-sanitized"
"$RB_ROOT/Tools/verify-song.sh"
mkdir -p "$RB_ROOT/.build/automation-checks"
for RB_RATE in 44100 48000 96000; do
    for RB_FRAMES in 64 128 512; do
        RB_RESULT="$RB_ROOT/.build/automation-checks/render-$RB_RATE-$RB_FRAMES.json"
        DYLD_INSERT_LIBRARIES="$RB_ROOT/.build/song-checks/libSongHeapGuard.dylib" \
            "$RB_PROBE" "$RB_ROOT" "$RB_ITERATIONS" "$RB_RATE" "$RB_FRAMES" --cxx --song --automation > "$RB_RESULT"
        python3 - "$RB_RESULT" <<'PY'
import json, sys
with open(sys.argv[1]) as source:
    result = json.load(source)
assert result['automationPoints'] == 262144, result
assert result['renderAllocationCalls'] == result['renderFreeCalls'] == result['errors'] == 0, result
assert result['samplePeak'] > 0 and result['p99MS'] < result['budgetMS'], result
print(f"Automation {result['sampleRate']:.0f} Hz/{result['frames']}: p99 {result['p99MS']:.3f}, max {result['maxMS']:.3f} ms; budget {result['budgetMS']:.3f} ms; allocation/free 0/0")
PY
    done
done
