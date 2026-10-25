import XCTest
import RedbirdCore
import RealtimeSupport
@testable import Redbird

@MainActor final class EngineControllerTests: XCTestCase {
    func testFreePayloadBackpressureKeepsLatestCoherentRack() throws {
        let mailbox = EngineMailbox(); let controller = EngineController(mailbox: mailbox)
        var tokens: [SnapshotToken] = []
        for _ in 0..<8 {
            controller.publishRack(RackPatternSnapshot())
            tokens.append(try XCTUnwrap(mailbox.claimSnapshot()).token)
        }
        let id = PatternID(bank: 0, slot: 0)!
        for note: UInt8 in [60, 72] {
            var p = TB303Pattern.empty()
            p.freeNotes = [.init(id: 9, midiNote: note, startBeat: 0.137, durationBeats: 0.611)]
            var steps = FixedPattern(revision: UInt64(note)); steps.engineOverride = .fm2
            controller.publishEditedPatterns(unit: .tb303One, id: id, patterns: [(id, steps)], synthPatterns: [(id, try FixedSynthPattern(pattern: p))])
        }
        XCTAssertNil(mailbox.claimSnapshot())
        mailbox.releaseSnapshot(tokens.removeFirst())
        controller.flushPending()
        let claim = try XCTUnwrap(mailbox.claimSnapshot())
        defer {
            mailbox.releaseSnapshot(claim.token)
            for token in tokens { mailbox.releaseSnapshot(token) }
        }
        XCTAssertEqual(rt_pattern_engine(rt_pattern(claim.pointer, 0, 0)), 4)
        XCTAssertEqual(rt_pattern_revision(claim.pointer, 0, 0), 72)
        XCTAssertEqual(rt_synth_pattern(claim.pointer, 0, 0)?.pointee.notes.0.note, 72)
        controller.flushPending()
        XCTAssertNil(mailbox.claimSnapshot())
    }

    func testParameterBackpressureCoalescesLatestValueAndDoesNotAcknowledgeFailure() {
        let m = EngineMailbox(); let c = EngineController(mailbox: m)
        for _ in 0..<1024 { XCTAssertTrue(m.trySubmit(.testValue(0))) }
        XCTAssertNil(c.setParameter(.s1Cutoff, value: 0.1))
        XCTAssertNil(c.setParameter(.s1Cutoff, value: 0.9))
        for _ in 0..<1024 { XCTAssertNotNil(m.pop()) }
        c.flushPending()
        let command = m.pop()!
        XCTAssertEqual(command.storage.parameter, ParameterID.s1Cutoff.rawValue)
        XCTAssertEqual(command.storage.value, 0.9)
        XCTAssertEqual(command.storage.revision, 1)
        XCTAssertNil(m.pop())
    }
    func testPendingTransportRetainsOrderAndCannotBeBypassed() {
        let m = EngineMailbox(); let c = EngineController(mailbox: m)
        for _ in 0..<1024 { _ = m.trySubmit(.testValue(0)) }
        c.start(); c.rewind()
        _ = m.pop() // A newer command must not bypass the pending pair.
        c.start()
        for _ in 0..<1023 { _ = m.pop() }
        c.flushPending()
        XCTAssertEqual(m.pop()?.storage.kind, 2)
        XCTAssertEqual(m.pop()?.storage.kind, 3)
        XCTAssertEqual(m.pop()?.storage.kind, 2)
        XCTAssertNil(m.pop())
    }
    func testStopCancelsPendingPlay() {
        let m = EngineMailbox(); let c = EngineController(mailbox: m)
        for _ in 0..<1024 { _ = m.trySubmit(.testValue(0)) }
        c.start(); c.stop()
        for _ in 0..<1024 { _ = m.pop() }
        c.flushPending(); XCTAssertNil(m.pop())
    }
    func testInvalidControlsNeverReachAudio() {
        let m = EngineMailbox(); let c = EngineController(mailbox: m)
        XCTAssertNil(c.setParameter(.s1Cutoff, value: .nan))
        XCTAssertNil(c.setParameter(.s1Cutoff, value: .infinity)); XCTAssertNil(m.pop())
        XCTAssertNotNil(c.setParameter(.s1Cutoff, value: 4)); XCTAssertEqual(m.pop()?.storage.value, 1)
    }
    func testFailedReplacementLeavesCurrentSessionRunning() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        engine.startPlayback()
        var l = [Float](repeating: 0, count: 64); var r = l
        engine.renderOffline(frameCount: 64, left: &l, right: &r)
        XCTAssertThrowsError(try engine.replaceSamples(urls: [:]))
        XCTAssertTrue(engine.clock.isPlaying); XCTAssertNil(engine.preparationError)
        for _ in 0..<4 { engine.renderOffline(frameCount: 64, left: &l, right: &r) }
        XCTAssertGreaterThan(l.map { abs($0) }.max() ?? 0, 0)
    }
    func testReconfigurationKeepsSampleOwnershipAndUsesNewRate() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        engine.startPlayback()
        try engine.reconfigure(sampleRate: 48000)
        XCTAssertFalse(engine.clock.isPlaying)
        engine.clock.bpm = 120; engine.startPlayback()
        var l = [Float](repeating: 0, count: 64); var r = l
        engine.renderOffline(frameCount: 64, left: &l, right: &r)
        XCTAssertEqual(engine.offlineSamplesPerStep, 6000)
        for i in 0..<100 {
            try engine.reconfigure(sampleRate: i % 2 == 0 ? 44100 : 48000)
            engine.startPlayback(); engine.renderOffline(frameCount: 64, left: &l, right: &r)
            engine.stopPlayback()
            XCTAssertTrue(l.allSatisfy(\.isFinite))
        }
        engine.shutdown()
    }
    func testMissingSamplesPreventPlaybackWithDiagnosis() {
        let engine = AudioEngine(startDevice: false, startPolling: false, sampleURLs: [:])
        XCTAssertNotNil(engine.preparationError)
        engine.startPlayback(); XCTAssertFalse(engine.clock.isPlaying)
        var l = [Float](repeating: 99, count: 64); var r = l
        engine.renderOffline(frameCount: 64, left: &l, right: &r)
        XCTAssertTrue(l.allSatisfy { $0 == 0 })
    }
}
