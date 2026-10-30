import XCTest
import RedbirdCore
@testable import Redbird

@MainActor final class PatternShiftActionsTests: XCTestCase {
    func testSynthShiftPublishesOnceOnlySelectedSlotAndInvalidatesQuantizationUndo() throws {
        let state = TB303State(unitId: 2)
        state.selectedBank = 2; state.selectedPatternInBank = 3
        state.snap = .sixteenth
        state.currentPattern = TB303Pattern(freeNotes: [.init(id: 5, midiNote: 64, startBeat: 0.14, durationBeats: 0.25)])
        let actions = SynthQuantizationActions(state: state)
        actions.quantize(selectedNoteID: nil, quantizeLengths: false)
        XCTAssertTrue(actions.canUndo)
        let before = state.patterns
        var publications = 0
        state.onPatternChanged = { _ in publications += 1 }
        XCTAssertTrue(state.shiftCurrentPattern(steps: 1))
        XCTAssertEqual(publications, 1)
        XCTAssertEqual(state.currentPattern.freeNotes?.first?.startBeat, 0.5)
        for index in state.patterns.indices where index != state.activePatternIndex { XCTAssertEqual(state.patterns[index], before[index]) }
        XCTAssertFalse(actions.canUndo)
        actions.undo()
        XCTAssertEqual(state.currentPattern.freeNotes?.first?.startBeat, 0.5)
    }

    func testDrumShiftIncludesAccentAndFlamWithHiddenTailUntouched() {
        let a = TR808State(), b = TR909State()
        a.currentPattern = .empty(); b.currentPattern = TR909Pattern()
        a.resizeCurrentPattern(steps: 8); b.resizeCurrentPattern(steps: 8)
        for row in 0..<12 {
            a.currentPattern.steps[row][7] = true
            b.currentPattern.steps[row][7] = row == 0 ? 1 : 3
        }
        let hiddenA = a.currentPattern.steps.map { Array($0.dropFirst(8)) }
        let hiddenB = b.currentPattern.steps.map { Array($0.dropFirst(8)) }
        a.shiftCurrentPattern(steps: 1); b.shiftCurrentPattern(steps: 1)
        for row in 0..<12 {
            XCTAssertTrue(a.currentPattern.steps[row][0])
            XCTAssertEqual(b.currentPattern.steps[row][0], row == 0 ? 1 : 3)
        }
        XCTAssertEqual(a.currentPattern.steps.map { Array($0.dropFirst(8)) }, hiddenA)
        XCTAssertEqual(b.currentPattern.steps.map { Array($0.dropFirst(8)) }, hiddenB)
    }
}

extension PatternShiftActionsTests {
    func testShiftedSongSourceRemainsSharedAndRoundTrips() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        engine.synth2State.selectedPatternInBank = 3
        engine.synth2State.currentPattern = TB303Pattern(engineOverride: .mini3, freeNotes: [.init(id: 8, midiNote: 67, startBeat: 3.5, durationBeats: 0.5)])
        let original = engine.synth2State.currentPattern
        _ = engine.songState.insert(unit: 1, pattern: 3, startBeat: 0, durationBeats: 8)
        _ = engine.songState.insert(unit: 1, pattern: 3, startBeat: 8, durationBeats: 4)
        engine.songState.setMode(.song)
        engine.synth2State.shiftCurrentPattern(steps: 1)
        let document = try RackDocumentCodec.decodeSong(RackDocumentCodec.encode(engine.songDocument(title: "Shift")))
        try engine.restoreSong(document)
        XCTAssertEqual(engine.songState.arrangement.tracks[1].map(\.pattern), [3,3])
        engine.synth2State.shiftCurrentPattern(steps: -1)
        XCTAssertEqual(engine.synth2State.currentPattern, original)
    }
}
