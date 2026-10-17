import XCTest
import RedbirdCore
@testable import Redbird
@MainActor final class BackendSwitchTests: XCTestCase {
    func testBackendReplacementPreservesControlsSamplesAndRemainsStopped() throws {
        let host=AudioEngine(startDevice:false,startPolling:false,backend:.legacy)
        host.synth1State.cutoff=0.8;host.clock.bpm=120;host.startPlayback()
        try host.selectBackend(.nativeReference)
        XCTAssertEqual(host.soundEngineBackend,.nativeReference);XCTAssertFalse(host.clock.isPlaying)
        XCTAssertEqual(host.synth1State.cutoff,0.8);XCTAssertNil(host.preparationError)
        host.startPlayback();var l=[Float](repeating:0,count:256),r=l
        host.renderOffline(frameCount:256,left:&l,right:&r)
        XCTAssertEqual(host.offlineSamplesPerStep,5512.5);XCTAssertGreaterThan(l.map(abs).max() ?? 0,0)
        try host.reconfigure(sampleRate:48000);XCTAssertEqual(host.soundEngineBackend,.nativeReference)
        host.startPlayback();host.renderOffline(frameCount:256,left:&l,right:&r)
        XCTAssertEqual(host.offlineSamplesPerStep,6000)
        try host.selectBackend(.legacy);XCTAssertEqual(host.soundEngineBackend,.legacy);XCTAssertFalse(host.clock.isPlaying)
    }
}
