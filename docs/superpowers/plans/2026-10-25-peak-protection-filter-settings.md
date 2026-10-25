# Peak protection and global filter settings

The user approved the peak-controlled audition, requested a middle setting and
an adjustment in preferences, and suggested synth slope/resonance fine controls.
Implement in the existing native branch, retaining the verified cutoff smoothing.

## Decisions

- Global peak protection 0–100%, default 50%; 0 bypasses gain reduction, 100%
  matches the audition's 0.7 threshold/6 dB knee, 0.5 ms attack, 30 ms release.
  Use 3 ms lookahead, linked stereo gain before the existing master waveshaper.
  All 13 AU buses have the same fixed delay even when strength is zero.
- Preferences persist independently of songs; missing fields migrate to defaults.
  Each of the six synth engines gets 12/24 dB output slope and 0–150% resonance
  scaling, default 24 dB/100%. Keep the existing four-pole feedback path when
  selecting its second-stage output, and crossfade taps to avoid state resets.
  Effective resonance stays in the engine's existing stable control domain.
- Expose stable non-song control addresses 0x7020, 0x7030–35, 0x7040–45.
  Preserve existing song/preset schema and AU addresses. Native production DSP
  supports these controls; reference/legacy backends keep their existing sound.
- Report exact fixed native latency to AU hosts and include it in standalone
  playback presentation. Reset invalidates queued audio without callback allocation.
- Build the regular installer after validation. Use 0.9.6/build 16 so the new
  installer can be distinguished from the existing 0.9.5 release. No Git publish
  or merge is repeated implicitly.

## Tasks

1. Write and observe failing native tests: lookahead/bus alignment, strength
   progression, stereo linking, reset silence, low-level transparency, sample rates.
   Implement isolated fixed-storage peak protector and wire engine/master/buses.
2. Write migration/persistence tests and native sound-change tests. Append global
   parameter mappings/defaults, settings fields and publication on owner replacement.
   Add smoothed per-engine resonance scaling and second/fourth-stage tap selection.
3. Add a dedicated SwiftUI settings tab with labeled slider/pickers and reset.
   Add AU/standalone latency handling and update offset assertions for delayed audio.
4. Render the private song at 0/50/100% for inspection, without storing song data.
   Run focused tests, full swift test, swift build, diff checks and fresh code review.
   Resolve findings; run regular package-installer.sh and inspect output metadata.

## Review focus

No callback allocation/locks; bounded lookahead; consistent delay on stems and
master; panic/reset flushing; parameter defaults after engine replacement; AU
state/automation address uniqueness; original settings/song migration; neutral
filter settings preserve the existing response; live changes are smoothed.

## Execution record

- Native lookahead/strength tests first failed on the old engine; settings migration
  and AU latency tests also failed before implementation. Native slope/resonance
  tests failed on both tracks of all six engines before their DSP was added.
- Initial full suite exposed zero-latency expectations. Updated tests now assert
  the same exact event boundaries shifted by the reported latency. Global live
  panic flushes queued audio immediately; per-channel MIDI panic remains delayed
  to preserve other tracks. Reset always discards queued master and stem audio.
- Reviewer found AU settings were incorrectly wired to the standalone preference
  store. The new tab now binds directly to the hosted instance and reads current
  restored/automated values. Only visible AU preferences refresh at 10 Hz.
- Ruling: new installer is 0.9.6/build 16, AU component revision 589826, to avoid
  replacing the existing release with an indistinguishable artifact. No commit,
  push or tag has been made for this follow-up.

## Completed validation

- Final suite: 36 reference + 162 core + 231 app tests = 429, five skipped,
  no unexpected failures. Final independent review found no important issue.
- Release build and regular installer packaging succeeded for 0.9.6/build 16,
  AU component revision 589826. App and embedded extension pass deep strict
  code-sign verification; package distribution/component metadata agree.
- Installer: `.build/Redbird-v0.9.6-Installer.pkg`, 105093359 bytes. Bundled
  content verification loaded original drums plus 27 sets/968 unique samples.
- Verified the running packaged app with native accessibility and screenshots:
  Klang & Filter shows strength 50%, all six 12/24 dB selectors and 100%
  resonance defaults; lower controls and reset button are reachable by scrolling.
- Native full-protection render and accepted offline audition have aligned
  correlation 0.99999990. Source song was not modified or added to the repo.

## Release preparation

The user subsequently requested versioning and Git publication. The prepared
0.9.6/build 16 version is the next release after published v0.9.5. Publish the
reviewed feature commit and annotated v0.9.6 tag, and fast-forward main per the
previously requested release workflow. The regular installer already carries
these exact version values; no further version increment is needed.
