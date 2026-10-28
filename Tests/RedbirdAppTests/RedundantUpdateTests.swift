import XCTest
import Combine
import RedbirdCore
@testable import Redbird

@MainActor final class RedundantUpdateTests: XCTestCase {
    func testRepeatedControlValuesDoNotFillAudioQueue() {
        let host = AudioEngine(startDevice: false, startPolling: false)
        defer { host.shutdown() }
        var l = [Float](repeating: 0, count: 64), r = l
        host.renderOffline(frameCount: 64, left: &l, right: &r)
        host.synth1State.cutoff = 0.73
        XCTAssertEqual(host.controller.mailbox.queueDepth, 1)
        for _ in 0..<128 { host.synth1State.cutoff = 0.73 }
        XCTAssertEqual(host.controller.mailbox.queueDepth, 1)
        host.synth1State.cutoff = 0.74
        XCTAssertEqual(host.controller.mailbox.queueDepth, 2)
    }
    func testRoutingDoesNotInvalidateAlreadyDisabledUnits() {
        let host = AudioEngine(startDevice: false, startPolling: false)
        defer { host.shutdown() }
        host.restoreMixer(nil) // Legacy compressor routing remains exclusive.
        var bass2Updates = 0, d8Updates = 0, d9Updates = 0
        let a = host.synth2State.objectWillChange.sink { bass2Updates += 1 }
        let b = host.tr808State.objectWillChange.sink { d8Updates += 1 }
        let c = host.tr909State.objectWillChange.sink { d9Updates += 1 }
        host.synth1State.pcfOn = true
        XCTAssertEqual(bass2Updates, 0); XCTAssertEqual(d8Updates, 0); XCTAssertEqual(d9Updates, 0)
        host.synth2State.pcfOn = true
        XCTAssertTrue(host.synth1State.pcfOn)
        XCTAssertEqual(d8Updates, 0); XCTAssertEqual(d9Updates, 0)
        host.synth1State.compOn = true
        host.fxState.masterCompOn = true
        XCTAssertFalse(host.synth1State.compOn)
        XCTAssertEqual(d8Updates, 0); XCTAssertEqual(d9Updates, 0)
        withExtendedLifetime([a,b,c]) {}
    }
}
