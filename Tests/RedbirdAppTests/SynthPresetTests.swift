import XCTest
import RedbirdCore
@testable import Redbird
@MainActor final class SynthPresetTests: XCTestCase {
    func testSynthSelectionAndExtraParametersRoundTripAndTransfer() throws {
        let engine = AudioEngine(startDevice:false,startPolling:false);defer{engine.shutdown()}
        engine.synth1State.engineKind = .fm2;engine.synth1State.shape=0.8
        let preset = try engine.instrumentPreset(unit:0,name:"FM")
        try engine.restorePreset(try PresetCodec.decode(PresetCodec.encode(.instrument(preset))),unit:1)
        XCTAssertEqual(engine.synth2State.engineKind,.fm2);XCTAssertEqual(engine.synth2State.shape,0.8)
        let song = try RackDocumentCodec.decodeSong(RackDocumentCodec.encode(engine.songDocument(title:"FM")))
        engine.synth1State.engineKind = .tb303
        try engine.restoreSong(song)
        XCTAssertEqual(engine.synth1State.engineKind,.fm2)
        let before=engine.songDocument(title:"FM")
        var bad=preset;bad.synthPatch?.release = .nan
        XCTAssertThrowsError(try engine.restorePreset(.instrument(bad),unit:0))
        XCTAssertEqual(engine.songDocument(title:"FM"),before)
    }
    func test303RangeRestorationAndModernSongKeepsFullRange() throws {
        let engine=AudioEngine(startDevice:false,startPolling:false);defer{engine.shutdown()}
        var settings=SettingsProfile();settings.bassRanges[1] = .init(minimum:0.2,maximum:0.3)
        engine.applySettings(settings)
        engine.synth1State.engineKind = .fm2
        renderAndPoll(engine)
        engine.synth1State.cutoff=0.95
        let song=engine.songDocument(title:"FM")
        engine.synth1State.engineKind = .tb303
        renderAndPoll(engine)
        XCTAssertEqual(engine.synth1State.cutoff,0.95, "Telemetry must preserve stored sound values")
        engine.synth1State.cutoff=0.8
        XCTAssertEqual(engine.synth1State.cutoff,0.3, "Future edits follow the active 303 bounds")
        try engine.restoreSong(song)
        XCTAssertEqual(engine.synth1State.cutoff,0.95)
    }

    private func renderAndPoll(_ engine: AudioEngine) {
        var left = [Float](repeating: 0, count: 64), right = left
        engine.renderOffline(frameCount: 64, left: &left, right: &right)
        engine.pollTelemetry()
    }
}
