#!/bin/sh
set -eu
RB_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
RB_BUILD="$RB_ROOT/.build/openrb-web"
: "${WASI_SDK_PATH:?Set WASI_SDK_PATH to the unpacked WASI SDK}"
mkdir -p "$RB_BUILD"
RB_STAGE=$(mktemp -d "$RB_BUILD/web-engine.XXXXXX")
trap 'rm -rf "$RB_STAGE"' EXIT HUP INT TERM
RUSTFLAGS="${RUSTFLAGS:+$RUSTFLAGS }-C panic=abort -C link-self-contained=no" \
    cargo build --release --locked --target wasm32-wasip1 \
    --manifest-path "$RB_ROOT/Vendor/OpenRB/Cargo.toml" --target-dir "$RB_BUILD"
RB_ENGINE="$RB_ROOT/Sources/RedbirdNativeEngine"
"$WASI_SDK_PATH/bin/clang++" --target=wasm32-wasip1 -mexec-model=reactor -std=c++17 -O3 \
    -ffp-contract=off -fno-exceptions -Wl,-z,stack-size=4194304 -Wl,--strip-all \
    -Wl,--export=malloc -Wl,--export=free \
    -Wl,--export=rb_web_create -Wl,--export=rb_web_load_pcm -Wl,--export=rb_web_render \
    -Wl,--export=rb_web_left -Wl,--export=rb_web_right \
    -Wl,--export=redbird_engine_destroy -Wl,--export=redbird_engine_reset \
    -Wl,--export=redbird_engine_set_parameter -Wl,--export=redbird_engine_get_parameter \
    -Wl,--export=redbird_engine_settle_offline_controls \
    -Wl,--export=redbird_engine_trigger_bass -Wl,--export=redbird_engine_note_off_bass \
    -Wl,--export=redbird_engine_pause_slide_bass \
    -Wl,--export=redbird_engine_trigger_drum -Wl,--export=redbird_engine_drum_step \
    -Wl,--export=rb_studio_web_create -Wl,--export=rb_studio_web_load_pad_pcm -Wl,--export=rb_studio_web_render \
    -Wl,--export=redbird_studio_destroy -Wl,--export=redbird_studio_reset \
    -Wl,--export=redbird_studio_configure_track -Wl,--export=redbird_studio_set_track_param \
    -Wl,--export=redbird_studio_set_drum_pad_param -Wl,--export=redbird_studio_set_master_param \
    -Wl,--export=redbird_studio_set_pad_linn_prom \
    -Wl,--export=redbird_studio_note_on_synth -Wl,--export=redbird_studio_note_off_synth \
    -Wl,--export=redbird_studio_trigger_bass -Wl,--export=redbird_studio_note_off_bass \
    -Wl,--export=redbird_studio_trigger_drum -Wl,--export=redbird_studio_trigger_metronome \
    -I "$RB_ENGINE/include" "$RB_ENGINE/src/RedbirdNativeEngine.cpp" "$RB_ENGINE/src/StudioEngine.cpp" \
    "$RB_ROOT/webversion/native/bridge.cpp" \
    "$RB_BUILD/wasm32-wasip1/release/libredbird_openrb.a" -o "$RB_STAGE/redbird.wasm"
python3 "$RB_ROOT/webversion/native/pack-samples.py" "$RB_ROOT/Sources/Assets/Audio" "$RB_STAGE/factory.pcm"
chmod 644 "$RB_STAGE/redbird.wasm"
python3 - "$RB_STAGE" "$RB_ROOT/webversion" <<'PY'
import hashlib
import re
import sys
from pathlib import Path

stage, web = map(Path, sys.argv[1:])
worker = (web / "sw.js").read_text()
revision = hashlib.sha256()
for asset in ("redbird.wasm", "factory.pcm"):
    revision.update((stage / asset).read_bytes())
for asset in re.findall(r"'\./([^']+)'", worker):
    if asset not in ("native/redbird.wasm", "native/factory.pcm"):
        revision.update((web / asset).read_bytes())
worker = re.sub(r"const DSP_REVISION = '[^']+';", f"const DSP_REVISION = '{revision.hexdigest()[:16]}';", worker)
(stage / "sw.js").write_text(worker)
PY
mv "$RB_STAGE/redbird.wasm" "$RB_STAGE/factory.pcm" "$RB_ROOT/webversion/native/"
if ! cmp -s "$RB_STAGE/sw.js" "$RB_ROOT/webversion/sw.js"; then
    mv "$RB_STAGE/sw.js" "$RB_ROOT/webversion/sw.js"
fi
