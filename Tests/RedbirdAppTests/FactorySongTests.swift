import XCTest
import RedbirdCore
@testable import Redbird

@MainActor final class FactorySongTests: XCTestCase {
    func testBothBundledSongsLoadTheirBanksSoundAndEffects() throws {
        XCTAssertEqual(FactorySongPreset.allCases.count, 2)
        for preset in FactorySongPreset.allCases {
            let song = try preset.load()
            let engine = AudioEngine(startDevice: false, startPolling: false)
            defer { engine.shutdown() }
            engine.documentURL = URL(fileURLWithPath: "/tmp/previous.rb338song")
            engine.clock.shuffle = 0.6
            engine.tr808State.compOn = true
            engine.startPlayback()
            try engine.loadFactorySong(preset)
            XCTAssertFalse(engine.clock.isPlaying)
            XCTAssertEqual(engine.clock.shuffle, 0)
            XCTAssertFalse(engine.tr808State.compOn)
            XCTAssertNil(engine.documentURL)
            XCTAssertEqual(engine.documentTitle, preset.title)
            XCTAssertEqual(engine.clock.bpm, song.bpm)
            XCTAssertEqual(engine.synth1State.patterns, song.synth1Patterns)
            XCTAssertEqual(engine.synth2State.patterns, song.synth2Patterns)
            XCTAssertEqual(engine.tr808State.patterns, song.tr808Patterns)
            XCTAssertEqual(engine.tr909State.patterns, song.tr909Patterns)
            XCTAssertEqual(engine.synth1State.cutoff, song.synth1Cutoff)
            XCTAssertEqual(engine.tr808State.bdLevel, song.tr808BdLevel)
            XCTAssertEqual(engine.fxState.delayFeedback, song.delayFeedback)
            XCTAssertEqual(engine.synth1State.patterns.count, 32)
        }
    }
    func testDefaultDemoUsesBundledCatalogAndSilentReplacesEditedSteps() throws {
        let song = try FactorySongPreset.redbirdDefault.load()
        XCTAssertEqual(DefaultSongs.loadDefaultSong()?.synth1Patterns, song.synth1Patterns)
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        engine.tr808State.patterns[31].steps[0][0] = true
        engine.tr909State.patterns[31].steps[0][0] = 3
        try engine.loadFactorySong(.silentDefault)
        let silent = try FactorySongPreset.silentDefault.load()
        XCTAssertEqual(engine.tr808State.patterns, silent.tr808Patterns)
        XCTAssertEqual(engine.tr909State.patterns, silent.tr909Patterns)
    }
}
