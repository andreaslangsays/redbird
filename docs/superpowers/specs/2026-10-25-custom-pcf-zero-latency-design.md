# Classic / Custom PCF with no added MIDI latency

## Intent and accepted direction

Keep the existing PCF available as Classic. Add a selectable Custom PCF with
user-authored patterns. The user chose a step editor with 16/32/64 steps.
Remove the protection's lookahead so live MIDI incurs no added DSP buffering.

## User-visible behavior

- Classic retains the existing 55 factory patterns, LP/BP and FREQ/Q/AMT/DEC.
- Custom has its own editable pattern: 16, 32 or 64 normalized step heights,
  tempo-synced over four beats, with a visible playhead and adjustable transition
  smoothing. The editor supports click/drag drawing, clear, and copying the
  currently selected Classic pattern as a starting point.
- Switching modes preserves each mode's settings. Old songs open in Classic.
  Custom selection, steps and smoothing persist with songs and AU host projects.
- Maximum filter opening and resonance limits apply to Custom, editable beside
  its pattern. Stored step heights are retained when lowering the opening cap.
  Defaults allow strong movement while constraining extremes; final numerical
  defaults are an implementation call to validate against the supplied song.
- Replace the 3 ms lookahead protector with immediate soft peak limiting. Keep
  adjustable strength in Klang & Filter, with the existing 50% default. No output
  bus is delayed; AU reports zero added latency, and standalone presentation no
  longer adds protection latency. Audio-device/buffer latency remains outside this.

## Approaches and tradeoffs

The user selected a step editor rather than a freehand continuous curve. This
reuses sequencer interaction patterns and makes tempo divisions predictable.
Parameter caps constrain filter extremes but cannot guarantee a safe master
sum. Immediate soft limiting therefore complements caps. It rounds overloads
without lookahead; compared with lookahead limiting, very strong peaks can have
more coloration. Preserve a final bounded output safety stage.

## Data and real-time boundaries

Custom patterns are optional song data, with defaults for existing documents.
Use a fixed-size validated render snapshot transferred outside the callback;
no audio-thread allocation, file IO or locks. Preserve existing automation
addresses and factory pattern data. Native production and reference behavior,
preview, document restoration and AU editor state must agree; explicitly gate
unsupported legacy/custom combinations rather than silently playing a factory
pattern. Edits to a playing pattern must not reset transport or other devices.

## Verification

Validate migration and roundtrip, both modes and switching, all step counts,
editing during playback, caps without destroying source values, shared routing,
AU/editor restoration, sample-rate independence, finite/bounded overload audio,
zero startup delay on master and stems, zero AU latency and responsive live MIDI.
Run the complete suite, a release build and independent review. Use the supplied
song for local audition without adding private song/audio data to Git.
