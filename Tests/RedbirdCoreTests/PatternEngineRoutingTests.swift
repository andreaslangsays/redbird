import XCTest
@testable import RedbirdCore

final class PatternEngineRoutingTests: XCTestCase {
    func testBoundPatternHoldsEffectiveEngineWhileTrackDefaultChanges() {
        var routing = PatternSynthRouting()
        XCTAssertTrue(routing.setTrackEngine(unit: 0, kind: .mini3))
        XCTAssertTrue(routing.latchPattern(unit: 0, override: .junoDCO))
        XCTAssertFalse(routing.setTrackEngine(unit: 0, kind: .fm2))
        XCTAssertEqual(routing.effectiveEngine(unit: 0), .junoDCO)
        XCTAssertEqual(routing.trackEngine(unit: 0), .fm2)
        XCTAssertTrue(routing.latchPattern(unit: 0, override: nil))
        XCTAssertEqual(routing.effectiveEngine(unit: 0), .fm2)
        XCTAssertEqual(routing.effectiveEngine(unit: 1), .tb303)
    }

    func testSameEngineBindingStillMasksSubsequentTrackChanges() {
        var routing = PatternSynthRouting()
        XCTAssertFalse(routing.latchPattern(unit: 1, override: .tb303))
        XCTAssertFalse(routing.setTrackEngine(unit: 1, kind: .supersaw))
        XCTAssertEqual(routing.effectiveEngine(unit: 1), .tb303)
        XCTAssertTrue(routing.latchPattern(unit: 1, override: nil))
        XCTAssertEqual(routing.effectiveEngine(unit: 1), .supersaw)
        XCTAssertFalse(routing.latchPattern(unit: 1, override: nil))
        XCTAssertEqual(routing.effectiveEngine(unit: 0), .tb303)
    }
}
