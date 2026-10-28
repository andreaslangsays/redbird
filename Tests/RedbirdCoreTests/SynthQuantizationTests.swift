import XCTest
@testable import RedbirdCore

final class SynthQuantizationTests: XCTestCase {
    private func note(_ id: UInt32 = 1, _ start: Double, _ length: Double = 0.13) -> SynthNoteEvent {
        SynthNoteEvent(id: id, midiNote: 64, startBeat: start, durationBeats: length, velocity: 0.73, isAccent: true)
    }
    private func quantize(_ pattern: TB303Pattern, _ grid: SynthQuantizationGrid = .sixteenth, selected: UInt32? = nil, lengths: Bool = false) -> TB303Pattern {
        SynthQuantization.quantized(pattern: pattern, grid: grid, selectedNoteID: selected, quantizeLengths: lengths)
    }
    func testEveryStraightAndTripletGridUsesNearestPointAndPreservesNoteIdentity() throws {
        let fixtures: [(SynthQuantizationGrid, Double)] = [(.whole,4),(.half,2),(.quarter,1),(.eighth,0.5),(.sixteenth,0.25),(.thirtySecond,0.125),(.sixtyFourth,0.0625)]
        for (grid, straight) in fixtures {
            for triplet in [false, true] {
                let step = straight * (triplet ? 2.0 / 3 : 1)
                let original = note(7, step * 0.6)
                let pattern = TB303Pattern(stepCount: 64, isTriplet: triplet, freeNotes: [original])
                let result = try XCTUnwrap(quantize(pattern, grid).freeNotes?.first)
                XCTAssertEqual(result.startBeat, step, accuracy: 1e-12)
                var expected = original; expected.startBeat = step
                XCTAssertEqual(result, expected)
            }
        }
    }
    func testOffIsIdentityAndSelectedScopeNeverFallsBackToWholePattern() {
        let pattern = TB303Pattern(freeNotes: [note(1,0.14),note(2,0.36)])
        XCTAssertEqual(quantize(pattern,.off), pattern)
        XCTAssertEqual(quantize(pattern, selected: 999), pattern)
        XCTAssertEqual(quantize(pattern, selected: 1).freeNotes?.map(\.startBeat), [0.25,0.36])
        XCTAssertEqual(quantize(pattern).freeNotes?.map(\.startBeat), [0.25,0.25])
    }
    func testEndBoundaryChoosesLastFittingGridWithoutTruncationAndKeepsHiddenNotes() {
        let pattern = TB303Pattern(stepCount: 4, freeNotes: [note(1,0.81,0.19),note(2,1.2,0.1)], retainedDurationBeats: 2)
        let result = quantize(pattern,.eighth)
        XCTAssertEqual(result.freeNotes?.map(\.startBeat), [0.5,1.2])
        XCTAssertEqual(result.freeNotes?.map(\.durationBeats), [0.19,0.1])
        XCTAssertEqual(result.durationBeats,1)
        XCTAssertEqual(result.retainedDurationBeats,2)
        let oversized = TB303Pattern(stepCount: 1, freeNotes: [note(1,0.1,0.5)], retainedDurationBeats: 1)
        XCTAssertEqual(quantize(oversized),oversized)
    }
    func testLengthQuantizationIsExplicitAndKeepsLengthsOnGridAtBoundary() {
        let pattern = TB303Pattern(stepCount: 4, freeNotes: [note(1,0.7,0.3)])
        XCTAssertEqual(quantize(pattern).freeNotes?.first?.durationBeats,0.3)
        let result = quantize(pattern, lengths: true)
        XCTAssertEqual(result.freeNotes?.first?.durationBeats,0.25)
        XCTAssertEqual(result.freeNotes?.first?.startBeat,0.75)
    }
    func testCollisionPreservesBothNotesAndOnlyInvalidSlideLinksAreCleared() throws {
        let a = note(1,0.1,0.4)
        var b = note(2,0.36,0.2); b.legatoFromID = 1
        var c = note(3,0.62,0.1); c.legatoFromID = 2
        let result = quantize(TB303Pattern(freeNotes: [a,b,c]))
        XCTAssertEqual(result.freeNotes?.map(\.id),[1,2,3])
        XCTAssertEqual(result.freeNotes?[1].legatoFromID,1)
        XCTAssertNil(result.freeNotes?[2].legatoFromID)
        XCTAssertNoThrow(try FreeSynthPatternEditing.validate(result))
        let collision = quantize(TB303Pattern(freeNotes: [note(1,0.14),note(2,0.16)]))
        XCTAssertEqual(collision.freeNotes?.map(\.startBeat),[0.25,0.25])
        XCTAssertEqual(collision.freeNotes?.count,2)
    }
    func testTripletBoundaryKeepsLastExactlyFittingPointDespiteSubtractionRounding() {
        let pattern = TB303Pattern(stepCount: 13, isTriplet: true, freeNotes: [note(1, 1.3, 5.0 / 6)])
        let result = quantize(pattern, .half)
        XCTAssertEqual(result.freeNotes?.first?.startBeat, 4.0 / 3)
        XCTAssertEqual(result.freeNotes?.first?.durationBeats, 5.0 / 6)
    }
    func testStepPatternMaterializesWithoutChangingStepsAndHalfTiesRoundForward() {
        let pattern = TB303Pattern(stepCount: 4)
        let result = quantize(pattern,.eighth)
        XCTAssertEqual(result.steps,pattern.steps)
        XCTAssertNotNil(result.freeNotes)
        let tie = quantize(TB303Pattern(freeNotes:[note(1,0.125)]))
        XCTAssertEqual(tie.freeNotes?.first?.startBeat,0.25)
    }
}
