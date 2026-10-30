import XCTest
import Combine
import RedbirdCore
@testable import Redbird

@MainActor final class SongIntegrationTests: XCTestCase {
    func testArrangementRoundTripsAndSourcePatternRemainsShared() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        let restored = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown(); restored.shutdown() }
        _ = engine.songState.insert(unit: 0, pattern: 3, startBeat: 0, durationBeats: 8)
        engine.songState.setMode(.song)
        engine.synth1State.patterns[3].steps[0].note = 7
        let document = engine.songDocument(title: "Blocks")
        XCTAssertEqual(document.version, 6)
        XCTAssertEqual(document.arrangement?.tracks[0][0].pattern, 3)
        try restored.restoreSong(RackDocumentCodec.decodeSong(RackDocumentCodec.encode(document)))
        XCTAssertEqual(restored.songState.arrangement, engine.songState.arrangement)
        XCTAssertEqual(restored.synth1State.patterns[3].steps[0].note, 7)
        let preset = PresetDocument.rack(try restored.rackPreset(name: "Sound"))
        try restored.restorePreset(preset, unit: nil)
        XCTAssertEqual(restored.songState.arrangement, document.arrangement)
    }
    func testOldSongResetsSongModeAndDoesNotInventBlocks() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        let old = engine.songDocument(title: "Old")
        XCTAssertNil(old.arrangement)
        engine.songState.insert(unit: 3, pattern: 2, startBeat: 4, durationBeats: 2)
        engine.songState.setMode(.song)
        try engine.restoreSong(old)
        XCTAssertEqual(engine.songState.arrangement, SongArrangement())
    }
    func testOpeningBlockSourceSelectsOnlyItsInstrumentAndRetainsSongMode() {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        engine.songState.setMode(.song)
        engine.openSongPattern(unit: 1, pattern: 17)
        XCTAssertEqual(engine.synth2State.selectedBank, 2)
        XCTAssertEqual(engine.synth2State.selectedPatternInBank, 1)
        XCTAssertEqual(engine.synth1State.activePatternIndex, 0)
        XCTAssertEqual(engine.songState.arrangement.mode, .song)
    }
    func testPlayheadUpdatesDoNotInvalidateWholeRackOrPublishArrangement() {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        var rackUpdates = 0, publications = 0
        let a = engine.objectWillChange.sink { rackUpdates += 1 }
        let b = engine.songState.$arrangement.dropFirst().sink { _ in publications += 1 }
        for value in 0..<100 { engine.songState.playheadBeat = Double(value) / 4 }
        XCTAssertEqual(rackUpdates, 0)
        XCTAssertEqual(publications, 0)
        withExtendedLifetime((a,b)) {}
    }
}
