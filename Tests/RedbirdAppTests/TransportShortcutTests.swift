import XCTest
import RealtimeSupport
@testable import Redbird

@MainActor final class TransportShortcutTests: XCTestCase {
    func testToggleStartsStopsAndRestartsTheNativeTransport() {
        let host = AudioEngine(startDevice:false,startPolling:false)
        defer { host.shutdown() }
        var left = [Float](repeating:0,count:64), right = left
        for playing in [true,false,true,false] {
            TransportShortcut.perform(on:host)
            XCTAssertEqual(host.clock.isPlaying,playing)
            host.renderOffline(frameCount:64,left:&left,right:&right)
            var telemetry = RTTelemetry()
            XCTAssertTrue(rt_read_telemetry(host.controller.mailbox.handle,&telemetry))
            XCTAssertEqual(telemetry.playing != 0,playing)
        }
    }
    func testHoldingSpaceDoesNotToggleAgainForKeyRepeat() {
        let host = AudioEngine(startDevice:false,startPolling:false)
        defer { host.shutdown() }
        TransportShortcut.perform(on:host)
        for _ in 0..<30 { TransportShortcut.perform(on:host,isAutoRepeat:true) }
        XCTAssertTrue(host.clock.isPlaying)
        TransportShortcut.perform(on:host)
        XCTAssertFalse(host.clock.isPlaying)
    }
    func testRapidToggleBeforeRenderDoesNotReplayStoppedGeneration() {
        let host = AudioEngine(startDevice:false,startPolling:false)
        defer { host.shutdown() }
        TransportShortcut.perform(on:host); TransportShortcut.perform(on:host); TransportShortcut.perform(on:host)
        var left = [Float](repeating:0,count:64), right = left
        host.renderOffline(frameCount:64,left:&left,right:&right)
        var telemetry = RTTelemetry()
        XCTAssertTrue(rt_read_telemetry(host.controller.mailbox.handle,&telemetry))
        XCTAssertTrue(host.clock.isPlaying); XCTAssertEqual(telemetry.playing,1)
        TransportShortcut.perform(on:host); host.renderOffline(frameCount:64,left:&left,right:&right)
        XCTAssertFalse(host.clock.isPlaying)
    }
}
