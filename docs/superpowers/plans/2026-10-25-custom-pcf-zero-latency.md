# Custom PCF and zero-latency peak protection

Approved specification: ../specs/2026-10-25-custom-pcf-zero-latency-design.md.
Execute inline on codex/custom-pcf-zero-latency; independent review at the end.

## Interfaces and decisions

- Core PCFConfiguration: Codable/Equatable mode (.classic/.custom), 16/32/64
  Float steps in 0...1, custom frequency/Q/amount/smoothing/LP-BP and maximum
  opening/resonance. Defaults: Classic, 32 steps, frequency .35, Q .65, amount .5,
  smoothing .1 (3–100 ms logarithmic-cutoff time constant), caps .85/.7.
  Resizing resamples existing heights; drawing interpolates skipped columns.
- Optional song pcfConfiguration is version4 when present; missing data is Classic.
  Persist Custom even after switching back. AU scalar addresses 0x7300–7307
  cover mode and custom controls; steps/length travel as a fixed render snapshot.
- RTRackSnapshot gains a small validated RTPCFPattern (length and64 floats).
  Update existing mailbox snapshot and host rack cache; audio copies no arrays.
  Native adapter installs steps only when length/values change. Native custom
  clock advances four beats/cycle without resetting on edits or mode switches.
- Replace PeakProtection ring/deque with immediate stereo-linked soft-knee gain.
  Retain strength .5 and control smoothing; no audio delay/envelope lookahead.
  All buses output immediately; declared AU/native latency is zero.
- Native Custom filter uses capped base+step*amount and capped Q, with selectable
  slew. Classic uses its original55-pattern envelope and3ms cutoff smoothing.
  Preview uses the same mapping. Disable selecting Custom on unsupported legacy
  backends and preserve stored data when changing backends.

## Work

1. Write failing immediate-output tests and AU zero-latency expectation. Replace
   protection buffering; update previous offset expectations to zero. Verify MIDI,
   stems, stereo, strength, reset and callback partition tests.
2. Write model validation/resizing/drawing/migration tests. Add PCFConfiguration,
   version4 song data, RTPCFPattern validation/init/accessors, snapshot publication,
   new scalar mappings and native custom clock/filter caps. Test fixed targets,
   timing at all lengths/rates, cap effect, edits without phase reset and Classic.
3. Bind app state, restoration, owner replacement, AU state/editor sync. Add native
   preview and Custom step editor sheet with16/32/64, drag drawing, smoothing,
   caps, clear and Classic import. Preserve mode-specific controls and add playhead.
4. Run focused tests then complete suite/build. Audition supplied song locally,
   inspect UI, request fresh review and resolve findings. Build installer if release
   metadata is updated; no new Git publication without the user's release request.

## Review focus

No audio buffers/added latency, zero-offset live MIDI, master/stem alignment,
malformed song/snapshot rejection, owner replacement, AU restoration without an
editor, live edits preserving transport, version4 backwards-safe migration, Classic
mapping intact, no callback allocation or locks, unsupported backend behavior.

## Verification completed

- Full `swift test`: 441 tests, 5 expected environment-dependent skips, 0 failures
  (36 reference, 171 core, 234 application tests).
- Independent review found and verified fixes for AU publication during Published
  willSet, Custom steps after native adapter replacement, and MIDI Learn bindings.
  Regression tests cover each issue; final review found no remaining major defects.
- Immediate master/drum-stem attacks and zero native/AU latency tested, including
  protection at full strength and 22.05–192 kHz sample rates.
- Local ten-second render of the supplied private song: finite bounded output in
  Classic and imported Custom, peaks approximately .861/.876. Private inputs and
  audio exports remain outside version control. This is a numerical check, not a
  claim that every audible click is eliminated for every setting.
- Release app/AUv3 and regular installer built as 0.9.7 (17); AU component version
  589827. App deep code-signature verification and installer metadata check pass.
- Native app inspection confirms selectable Custom panel and visible curve fit
  the rack. Automated further interaction was avoided while the user was editing
  the running app; model painting/resizing and AU persistence are covered by tests.
