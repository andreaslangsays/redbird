# OpenRB-338 in Redbirth338

The Rust sources under `orb-engine/src` and `rbs/src` are from OpenRB-338,
revision `31affcafb63d32922a9bb015890db3adbb6ecf60`, copyright © 2026 the
OpenRB-338 authors. See the [upstream checkout](https://github.com/andreaslangsays/OpenRB-338/tree/31affcafb63d32922a9bb015890db3adbb6ecf60)
and the [GPL-3.0-only license](../../LICENSE).

Redbird changes dated 2026-11-26 and 2026-11-27.

The two manifests retain the library dependencies and omit upstream test-only
dependencies. Redbird exposes OpenRB’s Tune table and continues the original
pitch table’s exponential curve past its original 6,144 entries. This keeps
all 128 MIDI pitches distinct across the full Tune range. The oscillator,
envelopes, slide, filter and coefficient generation use OpenRB’s Rust code. The bridge feeds that code
notes and 7-bit controls and renders blocks of 64 mono floats. Redbird starts
the first block at the first note after a reset. During playback, edits and
notes take effect on the next 44.1 kHz block available to the voice. The host
adapter converts other rates by causal linear interpolation and applies a
low-pass filter before downsampling below 44.1 kHz.

Redbird enables the ReBirth 2.0 model. Redbird still schedules note offsets,
gate lengths, Pattern and Song playback, and routes the voices through its
mixer and effects. The standalone app, AU and native audio export use this
same path. Rust tables and voice storage are prepared before rendering.

The native 808 and 909 also run OpenRB's original voice processing. Redbird
supplies their controller bytes and scheduled rows, including the 909 flam
pass, on its own transport. The bridge uses the existing factory and mod
resources by their original IDs. Imported kits are converted to the 44.1 kHz
PCM format used by OpenRB, with a separate scale to preserve baked levels
above PCM unity. The full drum mix accumulates voices in OpenRB's order.
Redbird's four drum stems tap the same voices without rendering them twice.

At other host rates, drum output is resampled. A machine starts its first DSP
block on its first hit after reset. Once running, OpenRB consumes changes at
its next 64-sample block boundary. Redbird's mixer, inserts, and master
processing follow the instrument outputs.

From the repository root, run `Tools/build-openrb.sh` before building with
SwiftPM. The script builds the native architecture by default. To prepare a
universal library, install both macOS Rust targets and run
`Tools/build-openrb.sh arm64 x86_64`. Pass matching architectures to SwiftPM.
The script wraps the Rust archive in a local XCFramework under `.build/openrb` so SwiftPM tracks the archive and links it into the app and AU.
