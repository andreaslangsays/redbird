# Redbird

<p align="center">
  <img src="Assets/AppIcon-Transparent.png" width="160" alt="Redbird Logo" />
</p>

<p align="center">
  <strong>Virtual Analog Rack Synthesizer & Drum Workstation for macOS</strong><br>
  <em>Standalone Application & AUv3 Audio Unit Plugin</em>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-13.0+-black?style=flat&logo=apple" alt="macOS 13+">
  <img src="https://img.shields.io/badge/Swift-5.9-orange?style=flat&logo=swift" alt="Swift 5.9">
  <img src="https://img.shields.io/badge/Architecture-Apple%20Silicon%20%7C%20Intel-blue?style=flat" alt="Universal Binary">
  <img src="https://img.shields.io/badge/Plugin-AUv3-green?style=flat" alt="AUv3">
  <img src="https://img.shields.io/badge/Version-2.0.2-crimson?style=flat" alt="v2.0.2">
  <img src="https://img.shields.io/badge/License-GPLv3-blue?style=flat" alt="License">
</p>

---

**Redbird** is a high-performance virtual analog studio rack workstation inspired by legendary hardware synthesizers and drum machines. Designed from the ground up for macOS using modern Swift, SwiftUI, and lock-free C++ DSP, Redbird combines vintage analog warmth, tactile hardware ergonomics, and seamless DAW integration.

---

## ⬇️ Download (macOS Standalone + AUv3)

Each release provides native macOS `.pkg` installers (including `Redbird.app` and the embedded `Redbird: Rack` AUv3 plugin) on the [GitHub Releases](https://github.com/andreaslangsays/redbird/releases/latest) page:

| Variant | Architecture | Download (Latest) | Download (v2.0.2) |
| :--- | :--- | :--- | :--- |
| **Apple Silicon** | `arm64` (M1 / M2 / M3 / M4) | [Redbird-arm64-Installer.pkg](https://github.com/andreaslangsays/redbird/releases/latest/download/Redbird-arm64-Installer.pkg) | [Redbird-v2.0.2-arm64-Installer.pkg](https://github.com/andreaslangsays/redbird/releases/download/v2.0.2/Redbird-v2.0.2-arm64-Installer.pkg) |
| **Universal Binary** | `arm64 + x86_64` (Apple Silicon & Intel) | [Redbird-universal-Installer.pkg](https://github.com/andreaslangsays/redbird/releases/latest/download/Redbird-universal-Installer.pkg) | [Redbird-v2.0.2-universal-Installer.pkg](https://github.com/andreaslangsays/redbird/releases/download/v2.0.2/Redbird-v2.0.2-universal-Installer.pkg) |

> Checksums: [SHA256SUMS.txt](https://github.com/andreaslangsays/redbird/releases/latest/download/SHA256SUMS.txt) · All releases: [github.com/andreaslangsays/redbird/releases](https://github.com/andreaslangsays/redbird/releases)

---

## What's new in 2.0.2

- **New Studio Mode (Flexible Multi-Track DAW) + Classic Mode**: Redbird 2.0 introduces a modern 4-zone DAW workspace alongside the authentic ReBirth-compatible **Classic Mode** (`⌘1` Studio / `⌘2` Classic):
  - **Dynamic Track Sidebar**: Add up to **32 tracks** in any combination (e.g., 5 individual synths + 1 drum machine, or multiple drum machines) with per-track Mute, Solo, Record-Arm, Volume, and live peak meters.
  - **Adaptive Top Instrument Panel**: Displays the exact controls for the selected track — compact for TB-303, full oscillator/filter/ADSR/character/LFO sections for Mini-3, Juno DCO, Supersaw, FM 2 and Wavetable, and a deep **Per-Pad Sound Designer** for drum tracks.
  - **Unified Drum Machine (12–16 Modular Pads) & Dedicated Drum Pattern Editor**: Mix Factory 808/909 samples, 27 built-in vintage sound packs, 378 LinnDrum/LM-1/Linn 9000 EPROMs, and custom WAV/AIFF files in one kit with per-pad Tune, Attack, Decay, Multimode Filter (`OFF/LP/HP/BP`), Drive, Snappy, Pan, Delay Send, and Choke Groups. Features an icon-based Drum Editor with **independent per-pad, per-step Accent, Velocity, and Flam** (no shared accent row).
  - **Large Central Piano Roll & Bank-Free Track Area**: Edit and live-record free polyphonic MIDI regions and loopable Pattern regions directly on a Logic Pro / Studio One–style timeline with dedicated compact lane headers, Cycle loop, Metronome, dynamic N-channel Mixer & Master FX drawer, 24-bit WAV export, and Classic→Studio song conversion.
- **Webversion Studio Mode**: Added the matching 4-zone Studio Mode (`webversion/studio.html` and inline switcher from `webversion/index.html`) plus WASM C++ Studio Engine bridge exports.

## What's new in 1.6.0

- **LinnDrum / LM-1 / Linn 9000 Engine on Drum 2**: Switch Drum 2 live between **TR-909**, **Linn 1980 (LM-1)**, **Linn 1982 (LinnDrum)**, and **Linn 1984 (Linn 9000)** with 2× oversampled 8-bit μ-law procedural EPROM synthesis, sample-clock tuning (`-12..+12 st`), Hi-Hat Decay VCA & choke, analog reconstruction filters, per-voice stereo panning, 20 classic/genre kits, a one-click Percussion set, and 378 swappable PROM chips via the **PROM** editor. All parameters persist in songs, presets, automation, and AUv3 state.
- **Glitch-free live drum sample-set switching**: Changing built-in sound packs, factory samples, or custom `.redbirdkit` packages on Drum 1 (TR-808) and/or Drum 2 (TR-909) now hot-swaps drum instances lock-free in C++ (`active` + decaying `tail` slot) while playback continues without stopping transport, cutting decaying voices, or producing audio clicks — in both the standalone app and AUv3.
- **Signal-flow & FX routing accuracy**:
  - Updated the native **Stereo Compressor** to a logarithmic dB threshold curve (`-6 dB` to `-36 dB`), matching the reference engine so per-channel compression audibly engages across the full knob range on drums and synths.
  - Bypassed channel-FX processors (Distortion, PCF, Compressor, and Master Compressor) now reset/drain cleanly when inactive so resonant PCF energy never accumulates while bypassed.
  - Fixed the Mixer's **Master COMP** button observation, made **GLOBAL POWER** rows clickable directly in the Mixer, renamed the misleading **KANAL-BYPASS** header to **KANAL-EFFEKTE**, dimmed bypassed/globally-off FX knobs and channel buttons, and added live clickable **S1 / S2 / D1 / D2** routing pills plus signal-aware mini-meters in the Master Effects bar.
  - **Neuer Song** and `.rbs` imports now cleanly reset Song Arrangement, Automation, Solo, and stale channel compressor states.

## Browser version

Redbird Web runs the same C++ and Rust audio engine in WebAssembly, including the six synth engines, both drum machines and the rack effects. The browser includes a step sequencer, a four-track arrangement and offline playback. See the [Redbird Web README](webversion/README.md) for local setup, session exchange and rebuild instructions.

## Song automation and audio output

Open **Song Automation** below the song arrangement. Each synth, drum machine, and FX/Master area has its own **AUTO** playback and **REC** arm control. Arm the desired areas, start Song playback, and move controls. A take ends at Stop or the first Song end, including when looping. Only touched parameters are replaced; untouched automation remains. Automation is saved with the song and AU state, including saves during recording. Delete and Undo/Redo are available in the panel; a curve editor is not included yet. Recalling a preset in the AU finishes the current automation take before importing its controls.

In standalone **Settings → Audio**, choose an output device or **Systemstandard**, and see the active device, sample rate, and buffer size. Device selection is saved independently of songs. Switching stops playback while the audio engine is prepared again. A disconnected preferred device falls back to the system output and is selected again when reconnected. AU output devices are managed by the DAW.

## Audio export, drum kits and synth character

- In the standalone app, choose **Ablage → Audio exportieren …** (⇧⌘E) for a 24-bit stereo WAV at 44.1 kHz. Song mode renders the arrangement once with an optional effect tail. Pattern mode renders the active patterns for the chosen number of bars. The export uses the current mixer, effects and solo selection.
- Choose **Presets → Drumkit-Editor …** to build a TR-808 or TR-909 kit. Each sample slot accepts a mono or stereo file and has preview, level, high-pass and low-pass controls. Saving bakes the processing into mono samples and creates a portable `.redbirdkit` package. Songs refer to the kit installed in the local library. On another Mac, import the same package before opening the song.
- **Drum 2 (TR-909)** also includes a switchable **LinnDrum** sound engine (**Linn 1980 (LM-1)**, **Linn 1982 (LinnDrum)**, and **Linn 1984 (Linn 9000)**) with 8-bit μ-law companded procedural EPROM synthesis, sample-clock tuning (`-12..+12 st`), Hi-Hat Decay VCA, analog reconstruction filters, per-voice stereo panning, a one-click Percussion set (Congas, Cowbell, Cabasa, Tambourine), 20 classic/genre kits, and 378 swappable PROM chips accessible via the **PROM** editor on Drum 2.
- Open **Einstellungen → Synth-Engines** for the oscillator, modulation and signal path of all six engines. For the modern engines, phase shape, analog drift and VCF/VCA order apply to both synth tracks. Juno DCO and Wavetable also offer an LFO rate multiplier. These settings live in the app preferences, or in the plugin state for an Audio Unit.

## 🎛 The Rack Architecture

Redbird mounts five essential studio units into a classic 19″ brushed-metal rack chassis with authentic warm amber/crimson LED indicators, tactile knobs, and dark walnut wood cheeks:

```
┌─────────────────────────────────────────────────────────────────────────────┐
│  REDBIRD MASTER HEADER  ·  [BPM] [SHUFFLE] [TRANSPORT] [PRESETS] [ZOOM]    │
├──────────────────────────────────────────────────────────────┬──────────────┤
│  SYNTH 1: TB-303 / Multi-Engine Bass Line                    │  MASTER FX   │
│  · Pitch, Cutoff, Resonance, Env Mod, Decay, Accent, Wave    │  · VU Meter  │
│  · Piano Roll Editor (Follow Playhead, Multi-Octave Zoom)    │  · Master Vol│
├──────────────────────────────────────────────────────────────┤  · PCF       │
│  SYNTH 2: TB-303 / Multi-Engine Bass Line                    │  · Delay     │
│  · Independent Engine, Patch Parameters & Patterns           │  · Distort   │
├──────────────────────────────┬───────────────────────────────┤  · Compressor│
│  DRUM 808: TR-808 Computer   │  DRUM 909: TR-909 Computer    │              │
│  · Bass, Snare, Toms/Congas  │  · Bass, Snare, Toms, Cymbals │              │
│  · Claves/Rimshot, Maracas   │  · Flam, Accent, Level, Decay │              │
├──────────────────────────────┴───────────────────────────────┴──────────────┤
│  DRUM STEP SEQUENCER: 16-Step Drag-to-Paint & Velocity Grid                 │
└─────────────────────────────────────────────────────────────────────────────┘
```

---

## Factory songs

Open **Presets → Mitgelieferte Songs** for the two original templates and five
original demos. Each new demo has a four-bar main groove in A1, a more active A2,
a sparse breakdown in A3, and an A4 with a drum fill. Switch the four tracks to
the same slot to hear each variation together. Patterns, sounds and effects are
editable and save as normal Redbird songs.

| Song | Style | BPM | Synth engines |
| --- | --- | --- | --- |
| Neon Acid | Acid | 132 | Acid Bass + Mini-3 |
| Voltage Steps | Electro | 118 | FM 2 + Acid Bass |
| Afterhours Keys | House | 124 | Mini-3 + Juno DCO |
| Echo Harbour | Dub | 92 | Acid Bass + Wavetable |
| Glass Skyline | Melodic | 108 | Supersaw + FM 2 |

## Song timeline editing (1.2.2)

Move and resize blocks using a stable snapped preview; release the mouse to commit one undoable edit. Clicking empty space places the source pattern in the containing grid cell. Click a block for its A1–D8 pattern chooser, or double-click to open its source editor. Hover previews show placement and resize affordances; each pattern slot has its own consistent color. Pattern replacement preserves the block's position and duration.

## Cyclic pattern shift (1.2.1)

The left/right arrow buttons in the step piano, poly/free roll and drum grid rotate the whole active pattern by one sequencer step. Content wraps at the active loop boundary; hidden storage stays protected. Free notes crossing the boundary keep their audible duration with a connected continuation. Repeated rotations retain the original notes without accumulating fragments; editing a fragment starts a new rotation reference. If a shift would exceed the note limit, the pattern remains unchanged.

## Song arrangement (1.2.0)

Select **SONG** beside the transport to play four independent block tracks.
Blocks reference the selected instrument’s A1–D8 patterns, so source edits are
audible everywhere that pattern appears. Click an empty lane to add its selected
pattern, drag blocks to move them, and drag the right edge to repeat or crop them.
Double-click opens the source editor. Duplicate and Undo/Redo are available;
**Command–Backspace** is the protected delete shortcut. Gaps pause only that
track’s sequencer; effect tails and live MIDI remain audible. **Song loopen**
repeats the arrangement; **Aus aktuellen Patterns starten** creates four explicit
start blocks. Arrangements save in songs, autosave and AU state. Old songs retain
Pattern mode. The rack uses one outer scroll area, keeping expanded Mixer and
Song panels and instrument editors reachable.

## Mixer and quantization (1.1.0)

The expandable **Mixer** panel offers four channel strips and a master strip in
both the standalone app and AUv3. Adjust volume, pan, delay send and independent
PCF, distortion and compressor wet amounts per channel. Existing effect buttons
remain bypass switches, and global effect controls shape the shared effect sound.
Multiple solos work together; **Alle Stumm aufheben** and **Alle Solo aufheben**
clear only their respective states. Effect amounts support MIDI learn and AU automation.
Older songs keep their original effect path until an effect amount is edited.
Save as a Redbird song or rack preset to retain the new mixer configuration.

Both synth piano rolls offer **Quantisieren** from 1/1 through 1/64, following
the pattern's straight or triplet timing. Quantize the selected note or the whole
pattern, with optional note-length quantization. Onsets alone preserve note lengths
and velocities. Undo is available until the next pattern edit.

## Mixer levels

Native channel faders and delay sends use the original ReBirth logarithmic
seven-bit gain curve; the master uses twice that curve. Drum instrument Level
knobs retain their separate squared curve. Synth engines share the same mixer
law as the 808 and 909. The five new factory mixes encode their intended gains
with these original controls. Per-engine and per-track dB trims remain separate.
Mixer and master faders display attenuation in dB relative to fully open; their
physical positions still follow the original curve. The bundled default song
starts both drum channels at the same unity fader setting.

For Acid Bass, the sixth common knob is **ACCENT**. The five modern engines use
that address for **LEVEL**: zero intentionally mutes the voice, including live
keyboard notes. Their panel now labels this explicitly and displays “Stumm” at zero.

## Klang & Filter preferences

The native engine's **Klang & Filter** settings include a stereo-linked peak
protector before master saturation (default 50%, adjustable 0–100%). It applies
immediate peak limiting without lookahead or added MIDI/audio latency.
PCF offers the original Classic patterns and a Custom step editor with 16/32/64
steps, adjustable transitions, a live curve preview, and independent limits for
filter opening and resonance. Custom patterns are saved in songs and AU state.
Each synth engine has a 0–150% resonance intensity control. The modern engines also offer a 12/24 dB-per-octave slope selector. OpenRB uses its fixed ReBirth filter topology.
Standalone preferences are global; hosted controls belong to each AU instance.

## ✨ Key Features

### 🎹 Synthesizers (SYNTH 1 & SYNTH 2)
- **Authentic TB-303 Bass Line**:
  - Both native 303 channels use the original Rust DSP from OpenRB-338 in ReBirth 2.0 mode.
  - Monophonic slide, accent and the original resonant filter. Redbird supplies the note events, gate lengths and mixer routing.
  - The DSP runs at 44.1 kHz in 64-sample blocks. The native adapter converts other host sample rates and applies Redbird’s velocity and level calibration.
  - Waveform selector (Sawtooth / Square).
- **Modern Multi-Synthesis Engines**:
  - **Mini-3**: Triple-oscillator fat vintage analog synth.
  - **Juno DCO**: Classic 80s chorus-infused polyphonic DCO warmth.
  - **Supersaw**: Wide detuned unison saws for modern electronic music.
  - **FM 2**: 2-operator frequency modulation with crisp metallic textures.
  - **Wavetable**: Digital wavetable synthesis with wave position and scan motion.
- **Advanced Piano Roll Editor**:
  - **Follow Playhead**: Automatically tracks playback and recording in real time.
  - **Vertical Resize**: Drag handle scales editor height from 180 pt to 720 pt with double-click reset and right-click presets.
  - **Octave Zoom**: Compact (8 pt · 5–6 octaves visible simultaneously), Normal (10 pt), and Large (12 pt).
  - **Free & Pattern Modes**: Polyphonic chord editing, slide ties, gate fraction trimming, and live MIDI recording.

### 🥁 Drum Machines (DRUM 808 & DRUM 909 / LINNDRUM)
- **OpenRB TR-808 and TR-909**:
  - The native macOS engine uses OpenRB’s Rust drum voices and the original sample slots for both machines.
  - Original tuning, decay, accent, hi-hat choke and 909 flam behavior, with the existing Audio Unit drum stems.
- **LinnDrum / LM-1 / Linn 9000 Engine (Drum 2)**:
  - Switch Drum 2 seamlessly between **TR-909**, **Linn 1980 (LM-1)**, **Linn 1982 (LinnDrum)**, and **Linn 1984 (Linn 9000)**.
  - 2× oversampled 8-bit μ-law procedural EPROM synthesis, sample-clock tuning (`-12..+12 st`), Hi-Hat Decay VCA & choke, analog reconstruction filters, per-voice stereo panning, 20 classic/genre kits, a one-click Percussion set, and 378 swappable PROM chips in the **PROM** editor.
- **27 Built-in Vintage Sound Packs (Live Hot-Swap)**:
  - Instant, click-free switching during active playback (standalone & AUv3) between factory samples, iconic kits (TR-606, CR-78, LinnDrum, SP-1200, Oberheim DMX, and more), and custom `.redbirdkit` packages without stopping transport or cutting decaying hits.
- **Tactile Step Sequencer**:
  - **Drag-to-Paint**: Click and drag across step buttons to swiftly enable or disable sequences.
  - Velocity and Flam accent editing per step.

### ⚡️ Master Effects & Routing
- **Pattern-Controlled Filter (PCF)**:
  - Tempo-synced resonant lowpass and bandpass filter with Classic (55 patterns) and Custom (16/32/64-step) modes.
- **Stereo Delay**:
  - Straight and triplet delay modes, feedback control, pan spread, and tempo sync.
- **Analog Distortion & Compressor**:
  - Soft-clip to heavy overdrive with shape control.
  - Punchy VCA compressor with logarithmic dB threshold (`-6 dB` to `-36 dB`) and variable ratio for both individual channels and Master.
- **Transparent Signal-Flow Routing**:
  - Independent per-channel wet mix & enable controls (**KANAL-EFFEKTE**) in the Mixer with clickable **GLOBAL POWER** switches, dimmed indicators for inactive/globally-off paths, clickable **S1 / S2 / D1 / D2** routing pills, and signal-aware effect mini-meters in the Master Effects bar.

### 💾 Session Management & Compatibility
- **Reliable Auto-Save & State Restoration**:
  - Automatically preserves exact state (engines, sound packs, knobs, mixer, volumes, patterns, tempo) on close or app switch.
  - Reopens instantly at the exact state you left off.
- **Recent Projects & ReBirth RBS Support**:
  - Opens and saves `.redbirdsong` and `.redbirdpattern` files.
  - Native parser and loader for classic Propellerhead ReBirth 338 (`.rbs`) songs and patterns.
- **Standalone Computer Keyboard**:
  - Play the selected rack MIDI target immediately, even with hardware MIDI disabled.
  - White keys: **A S D F G H J K L Ö Ä**; black keys: **W E T Z U O P** (German keyboard layout).
  - **Y/X** lowers/raises the selected synth's octave; each synth remembers its own octave and has octave buttons in the rack.
  - Hold several keys for chords on polyphonic engines. The 303 uses last-note priority and returns to the previous held note.
  - Drum machines use a fixed assignment of the eleven white keys to their eleven instruments; simultaneous hits are supported.
  - Text fields and command shortcuts keep normal keyboard behavior. Releasing focus stops keyboard notes. The AUv3 editor leaves the host keyboard untouched.
- **Original Drum Dynamics**:
  - Pattern hits use the original 808/909 soft, strong and flam gains, including the full Accent range.
  - Original PCM levels are preserved; MIDI velocity remains linear and independent of pattern dynamics.
- **Full MIDI Integration**:
  - MIDI Learn for all rack knobs and faders.
  - Live MIDI recording directly into sequencer patterns.

---

## 🚀 Getting Started

### Requirements
- macOS 13.0 (Ventura) or newer
- Apple Silicon (M1/M2/M3/M4) or Intel Core processor
- Standalone host or AUv3-compatible DAW (Logic Pro, Ableton Live, Reaper, GarageBand)

### Building from Source

Install Xcode 15+, the Swift toolchain and Rust 1.99.1 (the toolchain used by the pinned OpenRB revision). Install the Rust macOS target for the architecture you are building.

```bash
# Clone the repository
git clone https://github.com/andreaslangsays/redbird.git
cd redbird

# Compile the bundled OpenRB Rust sources, then build the app and AU
Tools/build-openrb.sh
swift build -c release

# Run the Swift test suite
swift test
```

### Packaging Application & Installer

Run the included packaging script to build the OpenRB library and create the local `.app` bundle and standalone `.pkg` installer (defaults to the host architecture, e.g. `arm64` on Apple Silicon):

```bash
# Host architecture only (e.g. arm64 on Apple Silicon)
sh Tools/package-app.sh

# Universal Binary (arm64 + x86_64; requires Rust targets aarch64-apple-darwin & x86_64-apple-darwin)
sh Tools/package-app.sh --universal
```

The output artifacts will be available in `.build/`:
- `.build/Redbird.app` (with embedded `RedbirdAU.appex`)
- `.build/Redbird-Installer.pkg`
- `.build/Redbird-v2.0.2-<arch>-Installer.pkg` (`arm64` or `universal`)

---

## ⌨️ Shortcuts & Navigation

| Shortcut | Action |
| :--- | :--- |
| `Cmd + Backspace` | Delete the selected note in the focused piano roll |
| `Option + Drag Note` | Edit free-note velocity without moving the note |
| `Esc` | Cancel drawing a note |
| `Space` | Play / Stop transport |
| `Enter` | Commit tempo / Return to beginning |
| `Cmd + N` | New song |
| `Cmd + O` | Open song (`.redbirdsong` or `.rbs`) |
| `Cmd + S` | Save current song |
| `Cmd + Shift + S` | Save song as... |
| `Cmd + Control + F` | Toggle fullscreen mode |
| `Double-Click Handle` | Reset synth piano roll height to standard (222 pt) |
| `Right-Click Handle` | Synth piano roll height presets (360 pt, 520 pt, 720 pt) |

---

### Piano Roll Editing

Click empty space to insert a note using the last edited length, or drag to draw a new length. Drag a note body to move it and its right edge to resize it. Free notes support arbitrary lengths with Snap Off and velocity values from 1–127, editable by slider, number or Option-drag. The classic 303 roll retains one note per step, gate lengths and Accent dynamics; moving notes never replaces occupied steps. Clicks select existing notes, and deletion requires Cmd-Backspace with the roll focused. Scrolling, Escape and pattern changes cancel pending drawing.

## 🧱 Repository Structure

```
.
├── Package.swift               # Swift Package Manager configuration
├── Sources/
│   ├── AppMain.swift           # Application entry point & lifecycle
│   ├── Audio/                  # Audio engine, clock, MIDI router, state management
│   ├── Model/                  # Sequencer patterns, synth models, control bindings
│   ├── UI/                     # SwiftUI & AppKit rack components, panels, editors
│   ├── RedbirdCore/            # Cross-platform core DSP and document codecs
│   ├── RedbirdNativeEngine/    # High-performance C++ audio rendering engine
│   └── RealtimeSupport/        # Real-time allocation-free audio thread primitives
├── Tests/                      # Comprehensive unit and integration test suite
├── Tools/                      # Packaging and verification scripts
└── Assets/                     # Application icons and branding assets
```

---

## 📄 License

**Redbird** is licensed under the [GNU General Public License v3.0 (GPLv3)](LICENSE)
(combining Redbird's original MIT-licensed codebase in [LICENSE-MIT](LICENSE-MIT),
the GPLv3-licensed OpenRB-338 engine, and the AGPLv3-licensed LinnDrum procedural
EPROM synthesis headers under GPLv3 Section 13 compatibility).

- OpenRB-338 is copyright © 2026 the OpenRB-338 authors; see
  [the vendored source notes](Vendor/OpenRB/README.md).
- The LinnDrum synthesis and PROM library headers in
  [Sources/RedbirdNativeEngine/src/LinnDrum](Sources/RedbirdNativeEngine/src/LinnDrum/README.md)
  are adapted from the AGPLv3 open-source project KnightDrum (copyright © 2026
  Knightsnare).
