import XCTest
import RedbirdCore
@testable import Redbird

@MainActor final class PianoRollInteractionTests: XCTestCase {
    private let note = SynthNoteEvent(id: 42, midiNote: 60, startBeat: 1, durationBeats: 0.5, velocity: 0.5)

    func testEveryInsertionLengthIsIndependentOfSnapAndTriplets() throws {
        let lengths: [(FreeSynthNoteLength, Double)] = [(.thirtySecond, 0.125), (.sixteenth, 0.25), (.eighth, 0.5), (.quarter, 1), (.half, 2), (.whole, 4)]
        for (length, expected) in lengths {
            for triplet in [false, true] {
                for snap in SynthSnap.allCases {
                    var pattern = TB303Pattern(stepCount: 64, isTriplet: triplet)
                    pattern.freeNotes = []
                    let inserted = try XCTUnwrap(FreeSynthRollInteraction.insertNote(midiNote: 60, startBeat: 0.13, durationBeats: length.durationBeats, in: &pattern, snap: snap))
                    XCTAssertEqual(inserted.durationBeats, expected, accuracy: 1e-9)
                }
            }
        }
        var pattern = TB303Pattern(stepCount: 16)
        pattern.freeNotes = []
        let clipped = try XCTUnwrap(FreeSynthRollInteraction.insertNote(midiNote: 60, startBeat: 3.75, durationBeats: FreeSynthNoteLength.whole.durationBeats, in: &pattern))
        XCTAssertEqual(clipped.durationBeats, 0.25)
    }

    func testDrawingCreatesOnReleaseAndSelectsExistingNotes() throws {
        var editor = FreeSynthRollEditorState()
        editor.noteLength = .half
        editor.beginGesture(at: CGPoint(x: 100, y: 675), hit: .none, patternIndex: 0)
        XCTAssertNil(editor.updateGesture(at: CGPoint(x: 102, y: 676), patternIndex: 0, columnWidth: 100))
        XCTAssertEqual(editor.endGesture(at: CGPoint(x: 102, y: 676), patternIndex: 0, columnWidth: 100), .insert(midiNote: 60, startBeat: 0.25, durationBeats: 2, velocity: 1))
        editor.beginGesture(at: CGPoint(x: 410, y: 675), hit: .body(note), patternIndex: 0)
        XCTAssertEqual(editor.selectedNoteID, 42)
        XCTAssertNil(editor.endGesture(at: CGPoint(x: 410, y: 675), patternIndex: 0, columnWidth: 100))
        editor.beginGesture(at: CGPoint(x: 100, y: 675), hit: .none, patternIndex: 0)
        XCTAssertEqual(editor.endGesture(at: CGPoint(x: 230, y: 675), patternIndex: 0, columnWidth: 100), .insert(midiNote: 60, startBeat: 0.25, durationBeats: 0.325, velocity: 1))
    }

    func testNoteBodiesMoveWithoutModeSwitchAndPreservePointerOffset() {
        var editor = FreeSynthRollEditorState()
        editor.beginGesture(at: CGPoint(x: 430, y: 675), hit: .body(note), patternIndex: 0)
        XCTAssertNil(editor.updateGesture(at: CGPoint(x: 432, y: 676), patternIndex: 0, columnWidth: 100))
        XCTAssertNil(editor.endGesture(at: CGPoint(x: 432, y: 676), patternIndex: 0, columnWidth: 100))
        editor.beginGesture(at: CGPoint(x: 430, y: 675), hit: .body(note), patternIndex: 0)
        XCTAssertEqual(editor.updateGesture(at: CGPoint(x: 530, y: 665), patternIndex: 0, columnWidth: 100), .move(id: 42, startBeat: 1.25, midiNote: 61, baseDurationBeats: 0.5))
        _ = editor.endGesture(at: CGPoint(x: 530, y: 665), patternIndex: 0, columnWidth: 100)
        editor.beginGesture(at: CGPoint(x: 100, y: 675), hit: .none, patternIndex: 0)
        XCTAssertEqual(editor.endGesture(at: CGPoint(x: 100, y: 675), patternIndex: 0, columnWidth: 100), .insert(midiNote: 60, startBeat: 0.25, durationBeats: 0.5, velocity: 1))
    }

    func testResizeUsesOriginalDurationWithoutJumpingToPointer() {
        var editor = FreeSynthRollEditorState()
        editor.beginGesture(at: CGPoint(x: 595, y: 675), hit: .resize(note), patternIndex: 0)
        XCTAssertNil(editor.updateGesture(at: CGPoint(x: 597, y: 675), patternIndex: 0, columnWidth: 100))
        XCTAssertEqual(editor.updateGesture(at: CGPoint(x: 635, y: 675), patternIndex: 0, columnWidth: 100), .resize(id: 42, durationBeats: 0.6))
    }

    func testResizeCanReturnToItsOriginalDurationAfterCrossingThreshold() {
        var editor = FreeSynthRollEditorState()
        editor.beginGesture(at: CGPoint(x: 595, y: 675), hit: .resize(note), patternIndex: 0)
        XCTAssertNil(editor.updateGesture(at: CGPoint(x: 595, y: 690), patternIndex: 0, columnWidth: 100), "Vertical movement alone cannot resize")
        XCTAssertEqual(editor.updateGesture(at: CGPoint(x: 635, y: 675), patternIndex: 0, columnWidth: 100), .resize(id: 42, durationBeats: 0.6))
        XCTAssertEqual(editor.endGesture(at: CGPoint(x: 595, y: 675), patternIndex: 0, columnWidth: 100), .resize(id: 42, durationBeats: 0.5))
    }

    func testPointerGesturesNeverDeleteAndCancellationSuppressesInsertion() {
        var editor = FreeSynthRollEditorState()
        editor.beginGesture(at: CGPoint(x: 430, y: 675), hit: .body(note), patternIndex: 0)
        XCTAssertNil(editor.endGesture(at: CGPoint(x: 430, y: 675), patternIndex: 0, columnWidth: 100))
        editor.beginGesture(at: CGPoint(x: 100, y: 675), hit: .none, patternIndex: 0)
        editor.cancelGesture()
        editor.beginGesture(at: CGPoint(x: 100, y: 675), hit: .none, patternIndex: 0)
        XCTAssertNil(editor.endGesture(at: CGPoint(x: 230, y: 675), patternIndex: 0, columnWidth: 100))
        editor.beginGesture(at: CGPoint(x: 100, y: 675), hit: .none, patternIndex: 0)
        editor.resetForPatternChange()
        XCTAssertNil(editor.endGesture(at: CGPoint(x: 100, y: 675), patternIndex: 1, columnWidth: 100))
        XCTAssertNil(editor.selectedNoteID)
    }

    func testSelectedArbitraryDurationBecomesNextInsertionLength() {
        var editor = FreeSynthRollEditorState()
        var custom = note
        custom.durationBeats = 0.611
        editor.beginGesture(at: CGPoint(x: 430, y: 675), hit: .body(custom), patternIndex: 0)
        _ = editor.endGesture(at: CGPoint(x: 430, y: 675), patternIndex: 0, columnWidth: 100)
        editor.beginGesture(at: CGPoint(x: 100, y: 675), hit: .none, patternIndex: 0)
        XCTAssertEqual(editor.endGesture(at: CGPoint(x: 100, y: 675), patternIndex: 0, columnWidth: 100), .insert(midiNote: 60, startBeat: 0.25, durationBeats: 0.611, velocity: 1))
    }

    func testOptionDragChangesVelocityWithoutMovingNote() {
        var editor = FreeSynthRollEditorState()
        editor.beginGesture(at: CGPoint(x: 430, y: 675), hit: .body(note), patternIndex: 0, adjustingVelocity: true)
        XCTAssertEqual(editor.endGesture(at: CGPoint(x: 530, y: 665), patternIndex: 0, columnWidth: 100), .velocity(id: 42, value: Float(74) / 127))
    }

    func testVelocityClampsAndKeepsInsertionDefaultIndependentOfSelection() throws {
        var editor = FreeSynthRollEditorState()
        XCTAssertNil(editor.setVelocityMIDI(84, selectedNote: nil))
        XCTAssertEqual(editor.insertionVelocityMIDI, 84)
        XCTAssertEqual(editor.setVelocityMIDI(0, selectedNote: note), .velocity(id: 42, value: 1.0 / 127))
        XCTAssertEqual(editor.insertionVelocityMIDI, 84)
        XCTAssertEqual(editor.setVelocityMIDI(999, selectedNote: note), .velocity(id: 42, value: 1))
        let state = TB303State(unitId: 1)
        state.engineKind = .junoDCO
        state.currentPattern.freeNotes = [note]
        let originalSteps = state.currentPattern.steps
        XCTAssertTrue(state.setFreeNoteVelocity(id: 42, velocity: 0))
        XCTAssertEqual(try XCTUnwrap(state.currentPattern.freeNotes?.first).velocity, 1.0 / 127, accuracy: 1e-7)
        XCTAssertTrue(state.setFreeNoteVelocity(id: 42, velocity: 2))
        XCTAssertEqual(state.currentPattern.freeNotes?.first?.velocity, 1)
        XCTAssertEqual(state.currentPattern.freeNotes?.first?.id, 42)
        XCTAssertEqual(state.currentPattern.freeNotes?.first?.startBeat, 1)
        XCTAssertEqual(state.currentPattern.steps, originalSteps)
        XCTAssertFalse(state.setFreeNoteVelocity(id: 42, velocity: .nan))
        XCTAssertFalse(state.setFreeNoteVelocity(id: 99, velocity: 0.5))
    }

    func testWholeAndHalfSnapQuantizeStraightAndTripletGrids() throws {
        let whole = try XCTUnwrap(SynthSnap.allCases.first { $0.title == "1/1" })
        let half = try XCTUnwrap(SynthSnap.allCases.first { $0.title == "1/2" })
        XCTAssertEqual(FreeSynthRollInteraction.quantizedBeat(3.1, snap: whole, triplet: false), 4)
        XCTAssertEqual(FreeSynthRollInteraction.quantizedBeat(1.6, snap: half, triplet: false), 2)
        XCTAssertEqual(FreeSynthRollInteraction.quantizedBeat(2.4, snap: whole, triplet: true), 8.0 / 3.0, accuracy: 1e-9)
        XCTAssertEqual(FreeSynthRollInteraction.quantizedBeat(1.1, snap: half, triplet: true), 4.0 / 3.0, accuracy: 1e-9)
    }

    func testLongSnapFallsBackToLastGridPositionInsideShortPattern() throws {
        for (steps, snap, target) in [(16, SynthSnap.whole, 3.0), (8, .half, 1.8), (4, .whole, 0.9)] {
            var pattern = TB303Pattern(stepCount: steps, freeNotes: [])
            let inserted = try XCTUnwrap(FreeSynthRollInteraction.insertNote(midiNote: 60, startBeat: target, durationBeats: 0.5, in: &pattern, snap: snap))
            XCTAssertEqual(inserted.startBeat, 0)
            XCTAssertEqual(inserted.durationBeats, 0.5)
            let moved = try XCTUnwrap(FreeSynthRollInteraction.moveNote(id: inserted.id, startBeat: target, midiNote: 62, in: &pattern, snap: snap))
            XCTAssertEqual(moved.startBeat, 0)
            XCTAssertEqual(moved.durationBeats, 0.5)
            XCTAssertEqual(moved.id, inserted.id)
        }
    }
}
