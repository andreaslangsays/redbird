import XCTest
import RedbirdCore
@testable import Redbird

@MainActor final class SongAutomationIntegrationTests: XCTestCase {
    private func example(_ engine: AudioEngine) -> RackSongDocument {
        var song = engine.songDocument(title: "Automation")
        song.arrangement = .init(tracks: [[.init(id: 1, pattern: 0, startBeat: 0, durationBeats: 4)], [], [], []], mode: .song)
        var automation = SongAutomationDocument()
        automation.tracks[0] = .init(enabled: true, lanes: [.init(address: UInt32(ParameterID.s1Volume.audioUnitAddress), baseValue: 0.8, points: [.init(beat: 0, value: 0.24)])])
        song.automation = automation
        song.version = 7
        return song
    }
    private func render(_ engine: AudioEngine) {
        var left = [Float](repeating: 0, count: 128), right = left
        engine.renderOffline(frameCount: 128, left: &left, right: &right)
    }
    func testSongSaveRestoreAndLegacyLoadClearAutomation() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        let song = example(engine)
        try engine.restoreSong(song)
        XCTAssertEqual(engine.songDocument(title: song.title).automation, song.automation)
        var invalid = song
        invalid.automation?.tracks[0].lanes[0].points[0].beat = .nan
        XCTAssertThrowsError(try engine.restoreSong(invalid))
        XCTAssertEqual(engine.songDocument(title: song.title).automation, song.automation)
        var legacy = song
        legacy.automation = nil; legacy.version = 6
        try engine.restoreSong(legacy)
        XCTAssertNil(engine.songDocument(title: song.title).automation)
    }
    func testPlaybackMirrorsControlsWithoutCapturingUIFeedback() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        let song = example(engine)
        try engine.restoreSong(song)
        try engine.automationState.session.setArmed(owner: .synthOne, armed: true)
        engine.startPlayback(); render(engine); engine.pollTelemetry()
        XCTAssertEqual(engine.synth1State.volume, 0.24, accuracy: 0.00001)
        engine.stopPlayback(); render(engine); engine.pollTelemetry()
        XCTAssertEqual(engine.songDocument(title: song.title).automation, song.automation)
    }
    func testSaveDrainsRecordedMovementsWithoutAnyUIPoll() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        try engine.restoreSong(example(engine))
        try engine.automationState.session.setArmed(owner: .synthTwo, armed: true)
        engine.startPlayback(); render(engine)
        engine.synth2State.cutoff = 0.17
        render(engine)
        let saved = try XCTUnwrap(engine.songDocument(title: "During take").automation)
        let lane = try XCTUnwrap(saved.tracks[1].lanes.first { $0.address == UInt32(ParameterID.s2Cutoff.audioUnitAddress) })
        XCTAssertEqual(lane.points.last?.value, 0.17)
        XCTAssertNotEqual(engine.automationState.session.synchronize().armedMask & 2, 0)
        engine.stopPlayback(); render(engine)
        XCTAssertNotNil(engine.songDocument(title: "Stopped").automation?.tracks[1].lanes.first)
    }
    func testPresetRestoreIsNotRecordedAsManualMovement() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        try engine.restoreSong(example(engine))
        engine.synth1State.cutoff = 0.17
        let preset = try engine.instrumentPreset(unit: 0, name: "Recall")
        engine.synth1State.cutoff = 0.85
        try engine.automationState.session.setArmed(owner: .synthOne, armed: true)
        engine.startPlayback(); render(engine)
        try engine.restorePreset(.instrument(preset), unit: 0)
        render(engine)
        engine.stopPlayback(); render(engine)
        let saved = try XCTUnwrap(engine.songDocument(title: "Recall").automation)
        XCTAssertFalse(saved.tracks[0].lanes.contains { $0.address == UInt32(ParameterID.s1Cutoff.audioUnitAddress) })
    }

    func testImmediateStopRearmAndRestartPreservesNewArms() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        try engine.restoreSong(example(engine))
        try engine.automationState.session.setArmed(owner: .synthOne, armed: true)
        engine.startPlayback(); render(engine)
        engine.synth1State.cutoff = 0.31; render(engine)
        engine.stopPlayback()
        try engine.automationState.session.setArmed(owner: .synthTwo, armed: true)
        engine.startPlayback(); render(engine)
        engine.synth2State.cutoff = 0.11; render(engine)
        let saved = try XCTUnwrap(engine.songDocument(title: "Restart").automation)
        XCTAssertTrue(saved.tracks[1].lanes.contains { $0.address == UInt32(ParameterID.s2Cutoff.audioUnitAddress) })
    }

}
