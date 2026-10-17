import XCTest
@testable import Redbird
final class FaderInteractionTests: XCTestCase {
    func testClicksOutsideShortCapReachEndpointsWhileGrabsPreserveValue() {
        XCTAssertEqual(FaderInteraction.startValue(current: 0.2, at: 41, height: 42), 0)
        XCTAssertEqual(FaderInteraction.startValue(current: 0.8, at: 1, height: 42), 1)
        XCTAssertEqual(FaderInteraction.startValue(current: 0.2, at: 30, height: 42), 0.2)
        XCTAssertEqual(FaderInteraction.startValue(current: 0.8, at: 12, height: 42), 0.8)
    }
    func testTrackClickEndpointsAndDragAcrossSmallFaders() {
        for height in [42.0, 44.0, 74.0] {
            XCTAssertEqual(FaderInteraction.value(at: 8, height: height), 1)
            XCTAssertEqual(FaderInteraction.value(at: height-8, height: height), 0)
            XCTAssertEqual(FaderInteraction.value(at: height/2, height: height), 0.5, accuracy: 0.00001)
            XCTAssertEqual(FaderInteraction.drag(start: 0.5, translation: -100, height: height, fine: false), 1)
            XCTAssertEqual(FaderInteraction.drag(start: 0.5, translation: 100, height: height, fine: false), 0)
            XCTAssertEqual(FaderInteraction.drag(start: 0.5, translation: -(height-16), height: height, fine: true), 0.75, accuracy: 0.00001)
        }
    }
}
