import XCTest
import RedbirdCore
@testable import Redbird

@MainActor final class PresetModelTests: XCTestCase {
    func test303PresetTransfersSoundWithoutPatternsMixerOrTempo() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        engine.synth1State.cutoff = 0.81; engine.synth1State.waveform = .square
        let before = engine.songDocument(title: "Before")
        let preset = try engine.instrumentPreset(unit: 0, name: "Acid")
        let decoded = try PresetCodec.decode(PresetCodec.encode(.instrument(preset)))
        try engine.restorePreset(decoded, unit: 1)
        XCTAssertEqual(engine.synth2State.cutoff, 0.81)
        XCTAssertEqual(engine.synth2State.waveform, .square)
        XCTAssertEqual(engine.synth2State.volume, before.parameters.first { $0.address == 0x2007 }!.value)
        XCTAssertEqual(engine.synth2State.patterns, before.patterns303Two)
        XCTAssertEqual(engine.clock.bpm, 140)
    }
    func testRackPresetRestoresSoundAndFXWithoutMusicalState() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        engine.synth1State.cutoff = 0.7; engine.fxState.delayFeedback = 0.61
        let preset = try engine.rackPreset(name: "Rack")
        engine.synth1State.cutoff = 0.1; engine.fxState.delayFeedback = 0.12
        engine.clock.bpm = 173; engine.clock.shuffle = 0.4
        engine.tr909State.patterns[31].steps[11][15] = 3
        let before = engine.songDocument(title: "Before")
        try engine.restorePreset(.rack(preset), unit: nil)
        XCTAssertEqual(engine.synth1State.cutoff, 0.7)
        XCTAssertEqual(engine.fxState.delayFeedback, 0.61)
        XCTAssertEqual(engine.clock.bpm, 173); XCTAssertEqual(engine.clock.shuffle, 0.4)
        XCTAssertEqual(engine.tr909State.patterns, before.patterns909)
    }
    func testCustomSamplePathsAreNeverMislabelledAsFactoryKit() throws {
        var urls = DrumSampleManager.bundledURLs()
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).aiff")
        try FileManager.default.copyItem(at: urls[1000]!, to: copy)
        defer { try? FileManager.default.removeItem(at: copy) }
        urls[1000] = copy
        let engine = AudioEngine(startDevice: false, startPolling: false, sampleURLs: urls)
        defer { engine.shutdown() }
        XCTAssertThrowsError(try engine.instrumentPreset(unit: 2, name: "Custom"))
        let before = engine.songDocument(title: "Before")
        XCTAssertThrowsError(try engine.restorePreset(.instrument(.defaults(.tr808, name: "Factory")), unit: 2))
        XCTAssertEqual(engine.songDocument(title: "Before"), before)
        XCTAssertNoThrow(try engine.instrumentPreset(unit: 0, name: "303"))
    }
    func testUnsupportedEngineRejectedBeforeMutationAndWrongFamilyRejected() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        var preset = try engine.instrumentPreset(unit: 0, name: "Unknown")
        preset.engine = .init(id: "thirdparty.future303", version: 1)
        let before = engine.songDocument(title: "Before")
        engine.startPlayback()
        XCTAssertThrowsError(try engine.restorePreset(.instrument(preset), unit: 0))
        XCTAssertTrue(engine.clock.isPlaying)
        XCTAssertThrowsError(try engine.restorePreset(.instrument(try engine.instrumentPreset(unit: 0, name: "303")), unit: 2))
        XCTAssertEqual(engine.songDocument(title: "Before"), before)
    }
}
