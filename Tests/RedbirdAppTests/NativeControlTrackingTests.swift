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

    func testTempoPotentiometerMappingAndFineStep() {
        let clock = SequencerClock()
        clock.bpm = 120.0
        XCTAssertEqual(clock.bpmPotentiometerBinding.wrappedValue, Float((120.0 - 20.0) / 220.0), accuracy: 0.0001)
        
        // Coarse drag (no fine flag): rounded to whole BPM
        clock.setNormalizedBPM(0.5, fine: false) // 20 + 0.5 * 220 = 130
        XCTAssertEqual(clock.bpm, 130.0)
        
        clock.setNormalizedBPM(Float(125.4 / 220.0), fine: false) // 20 + 125.4 = 145.4 -> 145
        XCTAssertEqual(clock.bpm, 145.0)
        
        // Fine drag: rounded to 1 decimal place
        clock.setNormalizedBPM(Float(125.44 / 220.0), fine: true) // 145.44 -> 145.4
        XCTAssertEqual(clock.bpm, 145.4)
        
        // Clamp min & max
        clock.setNormalizedBPM(-0.5, fine: false)
        XCTAssertEqual(clock.bpm, 20.0)
        clock.setNormalizedBPM(1.5, fine: false)
        XCTAssertEqual(clock.bpm, 240.0)
        
        // Reset to default
        clock.setNormalizedBPM(SequencerClock.defaultNormalizedBPM, fine: false)
        XCTAssertEqual(clock.bpm, 120.0)
    }

    func testShufflePotentiometerMappingAndFineStep() {
        let clock = SequencerClock()
        clock.shuffle = 0.0
        XCTAssertEqual(clock.shufflePotentiometerBinding.wrappedValue, 0.0)
        
        // Coarse drag: 1% resolution
        clock.setNormalizedShuffle(0.254, fine: false)
        XCTAssertEqual(clock.shuffle, 0.25, accuracy: 0.0001)
        
        // Fine drag: 0.5% resolution
        clock.setNormalizedShuffle(0.254, fine: true)
        XCTAssertEqual(clock.shuffle, 0.255, accuracy: 0.0001)
        
        // Clamp min & max
        clock.setNormalizedShuffle(-0.2, fine: false)
        XCTAssertEqual(clock.shuffle, 0.0)
        clock.setNormalizedShuffle(1.5, fine: false)
        XCTAssertEqual(clock.shuffle, 1.0)
    }
}
