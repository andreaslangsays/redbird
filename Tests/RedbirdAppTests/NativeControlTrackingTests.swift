import XCTest
@testable import Redbird

final class NativeControlTrackingTests: XCTestCase {
    func testMouseDownAndDragAreImmediateAndReleaseDoesNotChangeValue() {
        var knob=NativeControlTracking(kind:.knob)
        XCTAssertEqual(knob.begin(current:0.5,y:20,reset:false,fine:false),0.5)
        XCTAssertEqual(knob.move(y:10,fine:false),0.57,accuracy:0.00001)
        knob.end()
        XCTAssertFalse(knob.isTracking)
        XCTAssertEqual(knob.value,0.57,accuracy:0.00001)
        var fader=NativeControlTracking(kind:.fader(height:42))
        XCTAssertEqual(fader.begin(current:0.2,y:41,reset:false,fine:false),0)
        XCTAssertEqual(fader.move(y:8,fine:false),1)
        XCTAssertEqual(fader.begin(current:0.8,y:1,reset:false,fine:false),1)
    }
    func testFineDraggingResetAndClamping() {
        var knob=NativeControlTracking(kind:.knob,defaultValue:0.3)
        _=knob.begin(current:0.8,y:20,reset:true,fine:false)
        XCTAssertEqual(knob.value,0.3)
        XCTAssertEqual(knob.move(y:10,fine:true),0.315,accuracy:0.00001)
        XCTAssertEqual(knob.move(y:-10000,fine:false),1)
        XCTAssertEqual(knob.move(y:10000,fine:false),0)
        var fader=NativeControlTracking(kind:.fader(height:42))
        XCTAssertEqual(fader.begin(current:0.5,y:1,reset:false,fine:true),0.5)
        XCTAssertEqual(fader.move(y:-25,fine:true),0.75,accuracy:0.00001)
    }
}
