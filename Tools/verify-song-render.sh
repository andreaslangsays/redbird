#!/bin/sh
# Build RedbirdFoundationProbe in Release before running this script. This script
# deliberately does not acquire SwiftPM's shared workspace build slot.
set -eu
RB_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
RB_PROBE=${1:-"$RB_ROOT/.build/release/RedbirdFoundationProbe"}
RB_ITERATIONS=${2:-2048}
if [ ! -x "$RB_PROBE" ]; then
  echo "Build Release RedbirdFoundationProbe before running verify-song-render.sh" >&2
  exit 1
fi
"$RB_ROOT/Tools/verify-song.sh"
for RB_RATE in 44100 48000 96000; do
  for RB_FRAMES in 64 128 512; do
    RB_RESULT="$RB_ROOT/.build/song-checks/render-$RB_RATE-$RB_FRAMES.json"
    DYLD_INSERT_LIBRARIES="$RB_ROOT/.build/song-checks/libSongHeapGuard.dylib" \
      "$RB_PROBE" "$RB_ROOT" "$RB_ITERATIONS" "$RB_RATE" "$RB_FRAMES" --cxx --song > "$RB_RESULT"
    python3 - "$RB_RESULT" <<'PY'
import json, sys
with open(sys.argv[1]) as source:
    result = json.load(source)
assert result['songBlocks'] == 1024 and result['prebuiltEditSnapshots'] == 3, result
assert result['renderAllocationCalls'] == result['renderFreeCalls'] == result['errors'] == 0, result
assert result['samplePeak'] > 0, result
assert result['p99MS'] < result['budgetMS'], result
print(f"Song render {result['sampleRate']:.0f} Hz/{result['frames']} frames: median {result['medianMS']:.3f}, p99 {result['p99MS']:.3f}, p999 {result['p999MS']:.3f}, max {result['maxMS']:.3f} ms; budget {result['budgetMS']:.3f} ms; allocation/free 0/0")
PY
  done
done
