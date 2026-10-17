import XCTest
import RedbirdCore
import SwiftUI
import AppKit
@testable import Redbird

@MainActor final class PatternLengthEditorTests: XCTestCase {
    func testSynthLengthsAreIndependentPerSlotAndModeWithoutRemovingNotes() {
        let state = TB303State()
        state.resizeCurrentPattern(steps: 48, bpm: 120)
        XCTAssertEqual(state.currentPattern.stepCount, 48)
        state.setPatternMode(.free)
        state.resizeCurrentPattern(steps: 513, bpm: 120)
        state.currentPattern.freeNotes = [.init(id: 1, midiNote: 60, startBeat: 100, durationBeats: 2)]
        state.resizeCurrentPattern(steps: 17, bpm: 120)
        XCTAssertEqual(state.displayedStepCount, 17)
        XCTAssertEqual(state.currentPattern.freeNotes?.first?.startBeat, 100)
        state.setPatternMode(.pattern)
        XCTAssertEqual(state.displayedStepCount, 48)
        state.selectedPatternInBank = 1
        XCTAssertEqual(state.displayedStepCount, 16)
        state.selectedPatternInBank = 0
        state.setPatternMode(.free)
        XCTAssertEqual(state.displayedStepCount, 17)
    }

    func testFreeManualLengthUsesTempoAndTripletDuration() {
        let state = TB303State()
        state.setPatternMode(.free)
        state.resizeCurrentPattern(steps: Int.max, bpm: 120)
        XCTAssertEqual(state.currentPattern.durationBeats, 1800)
        state.currentPattern.isTriplet = true
        state.resizeCurrentPattern(steps: 17, bpm: 120)
        XCTAssertEqual(state.currentPattern.durationBeats, 17.0 / 6.0, accuracy: 1e-9)
        state.resizeCurrentPattern(steps: 0, bpm: 120)
        XCTAssertEqual(state.displayedStepCount, 1)
    }

    func testDrumResizeKeepsHiddenHitsAndOtherSlots() {
        let a = TR808State(), b = TR909State()
        a.resizeCurrentPattern(steps: 64); b.resizeCurrentPattern(steps: 64)
        a.editGridStep(instrument: 1, step: 63, value: 1)
        b.editGridStep(instrument: 1, step: 63, value: 3)
        a.resizeCurrentPattern(steps: 17); b.resizeCurrentPattern(steps: 17)
        XCTAssertTrue(a.currentPattern.steps[1][63]); XCTAssertEqual(b.currentPattern.steps[1][63], 3)
        a.selectedPatternInBank = 1; b.selectedPatternInBank = 1
        XCTAssertEqual(a.currentPattern.stepCount, 16); XCTAssertEqual(b.currentPattern.stepCount, 16)
        a.selectedPatternInBank = 0; b.selectedPatternInBank = 0
        XCTAssertEqual(a.currentPattern.stepCount, 17); XCTAssertEqual(b.currentPattern.stepCount, 17)
    }

    func testSynthCursorAdvancesThroughAll64Steps() {
        let state = TB303State()
        state.resizeCurrentPattern(steps: 64, bpm: 120)
        state.editStepIndex = 31
        state.advanceStep(forward: true)
        XCTAssertEqual(state.editStepIndex, 32)
        state.resizeCurrentPattern(steps: 17, bpm: 120)
        XCTAssertLessThan(state.editStepIndex, 17)
    }

    func testSwitchingToShortSlotClampsSynthCursor() {
        let state = TB303State()
        state.resizeCurrentPattern(steps: 64, bpm: 120)
        state.editStepIndex = 63
        state.selectedPatternInBank = 1
        XCTAssertLessThan(state.editStepIndex, 16)
    }

    func testMountedAcidFreeTimelineRendersAndFollowsLateRecordingPosition() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        let state = engine.synth1State
        state.setPatternMode(.free)
        state.resizeCurrentPattern(steps: 7200, bpm: 120)
        state.currentPattern.freeNotes = [.init(id: 1, midiNote: 48, startBeat: 1780, durationBeats: 1)]
        let playback = engine.playbackIndicators[0]
        let root = FreeSynthPianoRoll(state: state, playback: playback, audition: { _ in }, bpm: 120, isRecording: true)
        let view = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 240), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = view
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        func snapshot() throws -> Data {
            RunLoop.main.run(until: Date().addingTimeInterval(0.08))
            view.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        }
        let before = try snapshot()
        playback.update(position: .init(step: 7120, pattern: 0), playing: true, beatPosition: 1780)
        let after = try snapshot()
        XCTAssertNotEqual(before, after, "A distant recording position should move the visible section")
        func scrollViews(_ node: NSView) -> [NSScrollView] {
            ((node as? NSScrollView).map { [$0] } ?? []) + node.subviews.flatMap(scrollViews)
        }
        let timeline = try XCTUnwrap(scrollViews(view).max { ($0.documentView?.frame.width ?? 0) < ($1.documentView?.frame.width ?? 0) })
        XCTAssertGreaterThan(timeline.contentView.bounds.origin.x, 10000, "Recording should follow into distant pages")
        NotificationCenter.default.post(name: NSScrollView.willStartLiveScrollNotification, object: timeline)
        let manualOffset = timeline.contentView.bounds.origin.x
        playback.update(position: .init(step: 16, pattern: 0), playing: true, beatPosition: 4)
        _ = try snapshot()
        XCTAssertEqual(timeline.contentView.bounds.origin.x, manualOffset, accuracy: 1, "Manual scrolling suspends recording follow")
        XCTAssertEqual(state.displayedStepCount, 7200)
        XCTAssertEqual(state.currentPattern.freeNotes?.first?.startBeat, 1780)
        try after.write(to: URL(fileURLWithPath: "/tmp/redbird-long-free-roll.png"))
    }

    func testLongRollViewportUsesAbsoluteStepsAndOnlyIntersectingNotes() {
        let range = FreeSynthRollInteraction.visibleStepRange(offset: 62000, width: 620, columnWidth: 62, totalSteps: 14400)
        XCTAssertEqual(range, 1000..<1010)
        let notes: [SynthNoteEvent] = [
            .init(id: 1, midiNote: 60, startBeat: 249, durationBeats: 2),
            .init(id: 2, midiNote: 60, startBeat: 0, durationBeats: 1),
            .init(id: 3, midiNote: 60, startBeat: 260, durationBeats: 1)
        ]
        XCTAssertEqual(FreeSynthRollInteraction.visibleNotes(notes, steps: range, stepBeats: 0.25).map(\.id), [1])
        XCTAssertEqual(FreeSynthRollNoteIndex(notes: notes).notes(in: range, stepBeats: 0.25).map(\.id), [1])
    }
}
