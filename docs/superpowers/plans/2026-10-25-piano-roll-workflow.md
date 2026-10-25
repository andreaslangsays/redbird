# Piano Roll Workflow Implementation Plan

> **For agentic workers:** Use superpowers:executing-plans to implement task by task.

**Goal:** Safe modeless note editing and an installable versioned release.
**Architecture:** Keep separate classic step and free-note models; use one native focused pointer/keyboard surface. Resolve intent from hit targets, commit new notes on release and remember actual durations.
**Tech Stack:** Swift, SwiftUI, AppKit, XCTest, SwiftPM, pkgbuild.
**Spec:** docs/superpowers/specs/2026-10-25-piano-roll-workflow-design.md

## Global Constraints
- macOS 13; no new dependencies.
- Preserve classic step/gate and Accent semantics, free-note velocity and pattern representations.
- Command-Backspace is scoped to the focused canvas; pointer actions never delete.

## Review Focus
- Text-field focus and multiple roll instances must prevent cross-editor deletion.
- Scroll/Escape/pattern switches must cancel pending insertion.
- Non-preset remembered lengths must survive click insertion and snapping.
- Short-note handles must leave a usable move target.
- Classic horizontal movement must not overwrite another note.

### Task 1: Free roll gesture state
Files: FreeSynthRollInteraction.swift, PianoRollInteractionTests.swift.
- [x] Replace old mode expectations with failing tests for context-sensitive move/resize, drag insertion, remembered length, velocity gesture and cancellation.
- [x] Run `swift test --filter PianoRollInteractionTests` and observe failures.
- [x] Implement gesture intent and actual-duration memory; retain threshold/cancellation safeguards.
- [x] Run the same tests; expect zero failures.

### Task 2: Native input and classic interaction
Files: new PianoRollInputSurface.swift, StepPianoRollInteraction.swift, tests.
- [x] Test focus/repeat/modifier deletion policy and classic insert/select/move/resize/collision/cancel behavior.
- [x] Implement a first-responder canvas input surface and pure classic gesture state.
- [x] Wire both editors, remove tools/destructive buttons, add drawing preview/help and free velocity gesture.
- [x] Run piano roll and pattern editor tests; expect zero failures.

### Task 3: Verify and release
Files: packaging scripts, README, AU label, design/plan.
- [x] Review changes and run full tests; fix regressions.
- [x] Increment version 0.9.7 (17) to 0.9.8 (18), AU component revision monotonically.
- [ ] Build with `sh Tools/package-app.sh`; verify signatures and installer metadata.
- [ ] Commit feature and release metadata, fetch/reconcile origin/main if necessary, push main without force.
- [ ] Report commit, test results and absolute installer path.

## Execution record

- User explicitly authorized direct work on main, commit/push to origin/main and an installer build. Work remains in the existing clean checkout.
- Free gesture tests first failed on the missing velocity-gesture API. Updated the obsolete mode-only blank-click expectation to modeless insertion.
- 30 focused editor tests pass, including real AppKit pointer events, text-field focus isolation, arbitrary drawn length, Option-drag velocity and keyboard deletion.
- Fresh code review found concurrent-recording overwrite and viewport-change insertion risks in the classic editor. A native integration test reproduced both failures; both now pass after cancellation/commit guards.
- Chosen preservation behavior: cancel a stale classic gesture when recording changes its underlying pattern rather than overwrite new data. Classic dynamics remain binary Accent, as specified.
- Existing authored free notes on a 303 pattern use the free roll so the editor always changes the audible representation.
- Visual inspection: free-roll toolbar fits the rack width and retains length, snap, velocity, Accent and Slide controls.
- A minimum-gate hit-testing regression was reproduced: the painted short note extended beyond its clickable width. Hit testing now uses the same minimum extent as drawing.
- Final full `swift test`: Reference DSP 36, Core 171 (2 skipped), App 241 (3 skipped); zero unexpected failures. Existing expected audit failures remain expected.
