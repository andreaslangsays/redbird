import XCTest
import RealtimeSupport
@testable import RedbirdCore
@testable import Redbird
final class PlaybackTimelineTests: XCTestCase {
    func telemetry(tick: UInt64, step: Int, pattern: Int = 0, previous: Bool = true) -> EngineTelemetry {
        var t = RTTelemetry()
        t.playing=1;t.hasTriggered=1;t.previousWasPlaying=previous ? 1 : 0;t.generation=1
        t.lastTickClock=tick;t.blockStartClock=tick;t.blockHostTime=1_000_000_000+tick*1000;t.sampleRate=1_000_000
        for unit:UInt32 in 0..<4 { rt_set_unit_telemetry(&t,unit,UInt64(step),UInt64(pattern),UInt64(max(0,step-1)),0) }
        return EngineTelemetry(t)
    }
    func testIndicatorsWaitForAudioPresentationAndStopImmediately() {
        let timeline=PlaybackTimeline()
        let t=telemetry(tick:0,step:0,previous:false)
        XCTAssertFalse(timeline.update(t,now:1_000_000_000,ticksPerSecond:1_000_000_000,outputLatency:0.1,transportPlaying:true).isPlaying)
        XCTAssertTrue(timeline.update(t,now:1_100_000_000,ticksPerSecond:1_000_000_000,outputLatency:0.1,transportPlaying:true).isPlaying)
        XCTAssertFalse(timeline.update(t,now:1_110_000_000,ticksPerSecond:1_000_000_000,outputLatency:0.1,transportPlaying:false).isPlaying)
    }
    func testQueuedPresentationSupportsLatencyLongerThanOneStep() {
        let timeline=PlaybackTimeline()
        for tick:UInt64 in 0..<5 {
            let t=telemetry(tick:tick*50000,step:Int(tick),pattern:tick>=3 ? 1 : 0,previous:tick>0)
            let frame=timeline.update(t,now:1_000_000_000+tick*50_000_000,ticksPerSecond:1_000_000_000,outputLatency:0.15,transportPlaying:true)
            if tick<3 { XCTAssertFalse(frame.isPlaying) }
            else { XCTAssertEqual(frame.positions[0].step,Int(tick)-3);XCTAssertEqual(frame.positions[0].pattern,0) }
        }
        let frame=timeline.update(telemetry(tick:200000,step:4,pattern:1),now:1_350_000_000,ticksPerSecond:1_000_000_000,outputLatency:0.15,transportPlaying:true)
        XCTAssertEqual(frame.positions[0].step,4);XCTAssertEqual(frame.positions[0].pattern,1)
    }
}
