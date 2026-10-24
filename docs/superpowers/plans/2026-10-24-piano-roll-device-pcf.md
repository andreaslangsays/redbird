# Piano Roll, Device Solo and PCF Implementation Plan

> **For agentic workers:** Use superpowers:subagent-driven-development for independent editor and PCF work; integrate and review the complete result in this session.

**Goal:** Implement the approved piano roll controls, device solo, multi-device PCF routing and backend-aware movement preview.

**Architecture:** Preserve SwiftUI/Combine and existing parameter transport. Factor editor interaction into testable state, keep solo as an application-side effective MIX mask, and share pure PCF data/calculations between preview and DSP. DSP processing uses preallocated state only.

**Tech Stack:** Swift, SwiftUI, XCTest, SwiftPM, existing C++ DSP.

**Spec:** ../specs/2026-10-24-piano-roll-device-pcf-design.md (approved by user on 2026-10-24).

## Global Constraints

- macOS 13, no new dependencies or song format changes.
- No locks, allocation or UI work added to audio callbacks.
- Preserve separate backend algorithms and compressor routing rules.
- Three independent work areas; no concurrent edits to the same files.

## Review Focus

- Click versus drag, tiny movements and blank-space clicks must never accidentally delete or create notes.
- Length independent of snap; end-of-pattern clipping and pattern switches remain safe.
- Solo must preserve MIX choices across backend switches and reset on song load.
- Muted or extra PCF sources must not change envelope speed or contaminate audible sources.
- Preview must match the selected backend and remain legible within the effect-panel width.

### Task 1: Piano roll controls and deterministic interaction

**Files:** Sources/UI/Editors/FreeSynthPianoRoll.swift, FreeSynthRollInteraction.swift; Sources/Model/PatternEditorActions.swift; Tests/RedbirdAppTests/FreeSynthPianoRollTests.swift (or dedicated new test file).

**Interfaces:** Add note-length and tool enums plus testable interaction state; add `setFreeNoteVelocity(id:velocity:) -> Bool`. Existing insertion accepts duration and normalized velocity.

- [x] Add failing tests for all six lengths, independent snap, velocity clamping and stable IDs, explicit draw/select/delete and drag thresholds.
- [x] Run `swift test --filter PianoRoll` and verify new assertions fail before implementation.
- [x] Implement three tools, independent length, velocity controls and compact two-row toolbar. Clear selection/gesture on pattern changes. Preserve legacy step editor.
- [x] Run targeted tests and inspect mounted editor at standard width.

### Task 2: Multiple PCF sources and backend-aware preview

**Files:** Sources/RedbirdCore/Runtime/RenderKernel.swift; Sources/RedbirdCore/DSP/PCFFilter.swift; Sources/RedbirdReferenceDSP/ReferenceEngine.swift; Sources/RedbirdNativeEngine/src/RedbirdNativeEngine.cpp; new PCF preview model/view; Sources/UI/Units/RackEffectsPanel.swift; PCF tests.

**Interfaces:** A pure preview function returning normalized cutoff samples and duration in beats for backend, pattern, tempo, FREQ, AMT, DEC. RackEffectsPanel gets backend and tempo with defaults so existing callers remain valid. Root integration removes app-side PCF exclusion.

- [x] Add failing DSP tests for simultaneous PCF flags and invariance to an extra silent routed device; add preview tests for real pattern periods, decay and backend-specific mapping.
- [x] Run targeted tests and confirm failures.
- [x] Implement a shared stereo bus without per-device advancement of shared filter state. Preserve single-source processing order where possible; explicitly document bus insertion and multi-output handling.
- [x] Draw a static one-cycle cutoff curve with step guides and cycle duration, update only for relevant parameters. Derive preview from DSP data, no copied tables.
- [x] Run PCF/backend routing tests and verify finite output.

### Task 3: Device Solo and integration

**Files:** Sources/Audio/AudioEngine.swift, AudioEngine+Documents.swift; new RackSoloState.swift; Sources/UI/Components/RackUnitControls.swift; MainRackView.swift; tests.

**Interfaces:** `RackSoloState` publishes a four-bit mask, supports `toggle(unit:)`, `reset()` and `isAudible(unit:mixOn:)`. AudioEngine owns solo state, publishes effective MIX parameters and retains saved per-device MIX states.

- [x] Add failing tests for additive solo, MIX restoration, load reset, backend switch and simultaneous app PCF flags.
- [x] Run focused tests, confirm failures, implement solo transport and buttons beside MIX in both mixer layouts.
- [x] Remove app PCF exclusivity only; preserve compressor exclusivity. Pass active backend and BPM into effect preview.
- [x] Run focused editor/solo/routing/preview tests, then complete `swift test` and `swift build`.

### Task 4: Review and delivery

- [x] Review all changed code independently against spec and review focus.
- [x] Fix material findings with regression tests; run relevant tests after fixes.
- [x] Check diff whitespace, layout screenshots, and report results and limits. Leave changes on the local feature branch; no push, merge or publication.

## Execution ledger

- Started: approved scope; use current checkout on a new codex branch to keep the user's existing build workspace and immediate visibility. No external side effects.
- Task 3: Solo implemented as a transient render command (kind 11) with a retained raw MIX mask in RenderKernel, rather than effective persisted parameters. This prevents AU host state and automation from overwriting saved MIX choices.
- Task 3: RED found additional PCF exclusivity in song and rack-preset validators; remove PCF-only groups, retain compressor validation and update tests to reject conflicting compressor routes.
- Integration: PCF panel grows by74 points overall rack allowance; rack/AU canvas height1140 and instrument viewport1028 avoid clipping. Piano editor default/minimum250/208 retain the prior grid viewport after adding a toolbar row.
- Task 1 complete: 16 focused piano-roll tests passed, mounted1072×250 layout inspected; current length/snap values visible.
- Task 2 complete: shared-bus invariance and multi-output tests passed across backends; mounted190×1028 effect layout inspected.
- Task 3 complete: 10 solo/routing tests passed, mounted horizontal and compact mixer layouts inspected.
- Independent review: fixed coarse-snap end fallback (RED→GREEN), AU restore without editor retaining Solo (RED→GREEN), native/reference frozen PCF integrators after long mute (RED→GREEN), and preview output-rate cap (mounted reconfiguration RED→GREEN). No findings deferred.
- AU Solo uses a dedicated atomic monitor mask outside persisted host parameters; successful host song restore resets it without depending on an editor callback. Renderer applies changes on the next audio block.
- Preview follows actual output rate and AU host tempo; both cases have regressions. Host tempo is derived from completed render telemetry instead of stale parameter-tree tempo.

- Final verification: `swift test` passed: 33 reference-DSP +155 core +228 app tests (416 total, 5 skipped, no unexpected failures). Two pre-existing expected legacy audit failures remain marked as expected. `swift build` passed; `git diff --check` clean. Independent review findings fixed; no deferred findings.
