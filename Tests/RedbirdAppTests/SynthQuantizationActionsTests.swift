import XCTest
import RedbirdCore
@testable import Redbird

@MainActor final class SynthQuantizationActionsTests: XCTestCase {
    private func state() -> TB303State {
        let state = TB303State(unitId: 1)
        state.snap = .sixteenth
        state.currentPattern = TB303Pattern(freeNotes: [SynthNoteEvent(id: 1, midiNote: 60, startBeat: 0.14, durationBeats: 0.13)])
        return state
    }
    func testQuantizationPublishesOnceAndUndoRestoresOriginal() {
        let state = state(), original = state.currentPattern
        let actions = SynthQuantizationActions(state: state)
        var publications = 0
        state.onPatternChanged = { _ in publications += 1 }
        actions.quantize(selectedNoteID: nil, quantizeLengths: false)
        XCTAssertEqual(publications,1)
        XCTAssertEqual(state.currentPattern.freeNotes?.first?.startBeat,0.25)
        XCTAssertTrue(actions.canUndo)
        actions.undo()
        XCTAssertEqual(state.currentPattern,original)
        XCTAssertFalse(actions.canUndo)
    }
    func testUndoRefusesAnyInterveningPatternEditEvenIfLaterReverted() {
        let state = state(), actions = SynthQuantizationActions(state: state)
        actions.quantize(selectedNoteID: nil, quantizeLengths: false)
        XCTAssertTrue(actions.canUndo)
        let quantized = state.currentPattern
        state.currentPattern.freeNotes?[0].velocity = 0.5
        state.currentPattern = quantized
        XCTAssertFalse(actions.canUndo)
        actions.undo()
        XCTAssertEqual(state.currentPattern,quantized)
    }
    func testUndoRefusesPatternAndNoteSelectionChanges() {
        let state = state(), actions = SynthQuantizationActions(state: state)
        actions.quantize(selectedNoteID: nil, quantizeLengths: false)
        XCTAssertTrue(actions.canUndo)
        state.selectedPatternInBank = 1
        state.selectedPatternInBank = 0
        XCTAssertFalse(actions.canUndo)
        state.currentPattern.freeNotes?[0].startBeat = 0.14
        actions.quantize(selectedNoteID: 1, quantizeLengths: false)
        XCTAssertTrue(actions.canUndo)
        actions.selectionChanged()
        XCTAssertFalse(actions.canUndo)
    }
    func testPersistedSnapValuesAndSixtyFourthShareDrawingGrid() {
        for value in ["off","whole","half","quarter","eighth","sixteenth","thirtySecond","sixtyFourth"] {
            XCTAssertNotNil(SynthSnap(rawValue: value))
        }
        XCTAssertEqual(FreeSynthRollInteraction.quantizedBeat(0.04,snap: .sixtyFourth,triplet: false),0.0625)
        XCTAssertEqual(FreeSynthRollInteraction.quantizedBeat(0.04,snap: .sixtyFourth,triplet: true),1.0/24,accuracy:1e-12)
    }
}
