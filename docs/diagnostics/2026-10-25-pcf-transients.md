# PCF step transients — 2026-10-25

## Report and reproduction

The user supplied a song using Juno DCO and PCF38 at110BPM, LP. Stored controls:
FREQ0.3499307, Q0.751957, AMT0.20588395, DEC0.22373843;
Juno resonance0.79066294. Only Synth1 is audible. Global Juno engine trim,
which is outside song storage, was +3.497961dB. The user's source song was
read only and is not added to the repository.

The saved master compressor has ratio0 (1:1), so switching it off produces
identical samples. The original song rendered without global trim does not
reach the output guard; restoring the user's trim does. Strong sample
changes cluster just after PCF32nd-step triggers. Lowering either resonant
filter reduces sound depth without eliminating the control discontinuities.

## Change

Native and reference TPT PCF filters now slew normalized logarithmic cutoff
with a3ms one-pole time constant (about9ms for95% settling). First use/reset
starts directly at the requested cutoff; sample-rate setup recalculates the
native coefficient. This adds no latency buffer, allocation or locking.
Q, modulation amount, decay and steady-state gain are unchanged. Legacy
PCF is outside this fix because its topology is different and the reported
song uses the native backend. The preview remains the ideal target curve;
the extra transition is subpixel at the rack's overview scale.

## Measurements

Ten-second renders at44100Hz, including saved global engine trim:

| Measurement | Original | Smoothed |
| --- | ---: | ---: |
| Left RMS |0.1967503|0.2015084|
| Stereo sample peak |0.8912508|0.8912508|
| Largest stereo adjacent-sample change |0.1744238|0.1394603|

For the listening comparison only, the corrected render is attenuated
by0.9726524 to match the original stereo RMS. With that matching,2–5kHz
energy is40.05% lower. Without the global boost, the same band falls by
roughly three quarters. Neither measurement establishes that every perceived
click is gone; user audition remains necessary. Smoothing does not replace
an overload limiter, and the global boost can still drive master saturation.

## Verification

The reference upward-step regression was observed failing at all three
sample rates before smoothing. The native integration regression was also
observed failing when smoothing was deliberately bypassed and passed after
restoration. Tests cover44100/48000/96000Hz, both directions and LP/BP,
static resonance gain and reset behavior. An independent review found no
blocking issue; its native and mode-coverage requests were addressed.

Listening artifacts are local build outputs in `.build/pcf-diagnostics/`:
`FIRST-LO-Original.wav`, `FIRST-LO-Geglaettet.wav`, `measurements.json`.
The temporary song-specific diagnostic test was removed so the permanent
suite does not depend on a user's private file or machine settings.

Final verification: `swift test` passed across all three test bundles: 420 tests,
5 skipped, no unexpected failures. `swift build` and `git diff --check` also passed.

## User audition follow-up

The user reported that clicks remain objectionable in the smoothed comparison.
The 3 ms change is therefore an experimental partial mitigation, not a confirmed
fix of the reported issue. Do not ship it as a complete click fix on test or
spectral evidence alone.

A second controlled render reduces master input by 12 dB while retaining the
same PCF movement, Q and Juno trim. Both that file and the current smoothing
baseline are scaled to stereo RMS 0.10 after rendering, with no PCM clipping.
Their peaks are respectively 0.78584 and 0.44093. The lower-drive render has a
higher crest factor: resonance peaks persist before master saturation. Audition
is needed to distinguish clipping distortion from objectionable resonant bursts.
Diagnostic files: `Diagnose-A-Bisherige-Glaettung.wav` and
`Diagnose-B-Weniger-Master-Saettigung.wav` in `.build/pcf-diagnostics/`.
No further production DSP change has been made in response to this feedback.
The temporary song-specific renderer was removed again after this comparison.

### Peak-control listening experiment

The user described the clicks as continuous but improved. This response did
not explicitly identify whether the lower-master-drive comparison was heard,
so it does not establish master saturation as the sole audible cause.

Inverting the monotonic rational master waveshaper in the low-drive render
(which does not reach the output guard) reconstructs pre-saturation samples.
Peak magnitude is approximately 2.0172, with stereo RMS 0.24336. About 0.95% of
frames exceed 0.9. These are multi-sample resonant bursts, not merely isolated
sample discontinuities.

An offline-only experiment applies stereo-linked soft-knee peak control before
the existing waveshaper: 3 ms lookahead, 0.5 ms attack, 30 ms release, threshold
0.7 and 6 dB knee. Reconstructed pre-saturation peaks fall to 0.70055. Maximum
gain reduction is 9.19 dB, and reduction exceeds 1 dB on 22.9% of frames.
Both listening files have stereo RMS 0.19660158; processed peak is 0.64015
versus 0.86688 for the smoothing baseline. Largest adjacent-sample changes are
0.07099 versus 0.13565. These measurements are not perceptual validation.

Artifacts: `Diagnose-D-Resonanzspitzen-abgefangen.wav` and
`Diagnose-D-Vergleich-ohne-Spitzenbegrenzung.wav`. This is an offline listening
experiment, not a production limiter implementation. Native integration would
need to account for lookahead latency, AU buses/host reporting, reset behavior,
and stereo linking, rather than silently adding delay to the master alone.

## Integrated result approved for building

The user accepted the peak-controlled audition, suggested the midpoint, and
requested an adjustment in preferences plus synth filter character controls.
The native engine now has a stereo-linked pre-waveshaper protector, strength
0–100% with a 50% default, using the audition's threshold, knee and time constants.
A fixed ceil(sampleRate * 0.003) frame delay is applied to all 13 output buses;
AU hosts receive the exact latency and standalone playback presentation includes
it. Global panic/reset invalidates queued audio. Per-channel MIDI panic follows
the declared delay, preserving other channels.

At the original song controls and saved Juno trim, native renders measure:

| Strength | Raw stereo peak | Raw stereo RMS | Max adjacent-sample change |
| --- | ---: | ---: | ---: |
| 0% | 0.891251 | 0.202120 | 0.139460 |
| 50% | 0.861256 | 0.188362 | 0.101101 |
| 100% | 0.564904 | 0.173468 | 0.062641 |

The midpoint reduces average level by approximately 0.61 dB. Listening copies
only are RMS matched; production does not add automatic makeup gain. Native
full protection agrees closely with the accepted offline audition after latency
alignment. New listening files are `FIRST-LO-Spitzenschutz-{0,50,100}.wav`.

All six native synth engines additionally support smoothed second/fourth-stage
output selection (12/24 dB per octave) and resonance scaling (0–150%, constrained
to each model's existing stable domain). Default 24 dB/100% preserves the prior
response. A low-level fixed-cutoff sine check measured -11.956/-24.008 dB per
upper octave for Acid Bass and -12.051/-24.102 dB for the modern ladder.

Standalone settings migrate missing fields to defaults and republish after
owner replacement. The AU tab binds directly to its own restored/automated
parameters and persists in AU state, independently of app preferences.

Final integrated verification: `swift test` passed 429 tests across three
bundles, five skipped, no unexpected failures. Tests cover native strength,
low-level transparency, four sample rates, 13 buses, stereo linking, uneven
callback sizes, reset/panic, every synth/track, preferences migration and AU
state/editor bindings. Independent follow-up review found no remaining important
correctness issues. Release installer build uses version 0.9.6/build 16.
