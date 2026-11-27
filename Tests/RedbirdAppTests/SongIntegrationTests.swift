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

    func testWebSessionBridgeImportsRedbirdWebArrangementAndPatternsIntoDesktopEngine() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }

        let noteStep: [String: Any] = ["on": true, "note": 48, "accent": true, "slide": true, "gate": 0.36]
        let restStep: [String: Any] = ["on": false, "note": 36, "accent": false, "slide": false]
        let synthPattern: [[String: Any]] = [noteStep] + Array(repeating: restStep, count: 15)
        let blankSynthPattern: [[String: Any]] = Array(repeating: restStep, count: 16)
        let synthPatterns: [[[String: Any]]] = [synthPattern] + Array(repeating: blankSynthPattern, count: 7)

        var drumRow0 = Array(repeating: 0, count: 16)
        drumRow0[0] = 2 // accented kick on step 0
        drumRow0[4] = 1
        let emptyDrumRow = Array(repeating: 0, count: 16)
        let drumPattern: [[Int]] = [drumRow0] + Array(repeating: emptyDrumRow, count: 10)
        let emptyDrumPattern: [[Int]] = Array(repeating: emptyDrumRow, count: 11)
        let drumPatterns: [[[Int]]] = [drumPattern] + Array(repeating: emptyDrumPattern, count: 7)
        var patterns909 = drumPatterns
        patterns909[0][0][0] = 4
        let voices: [[String: Any]] = Array(repeating: ["level": 0.8, "tune": 0, "decay": 0.5], count: 11)

        let webSession: [String: Any] = [
            "version": 1,
            "title": "iPad Web Session",
            "tempo": 134,
            "swing": 0.14,
            "mode": "song",
            "tracks": [
                ["type": "bass", "pattern": 0, "level": 0.7, "pan": -0.2, "mute": false, "solo": false,
                 "wave": "square", "tune": 0, "cutoff": 0.64, "resonance": 0.52, "env": 0.7, "decay": 0.4, "accent": 0.6,
                 "patterns": synthPatterns],
                ["type": "bass", "pattern": 1, "level": 0.5, "pan": 0.2, "mute": false, "solo": false,
                 "wave": "sawtooth", "tune": -5, "cutoff": 0.42, "resonance": 0.48, "env": 0.6, "decay": 0.35, "accent": 0.55,
                 "patterns": synthPatterns],
                ["type": "808", "pattern": 0, "level": 0.85, "pan": 0.0, "mute": false, "solo": false,
                 "voices": voices, "patterns": drumPatterns],
                ["type": "909", "pattern": 0, "level": 0.8, "pan": 0.0, "mute": true, "solo": false,
                 "voices": voices, "patterns": patterns909]
            ],
            "nativeSettings": ["12288": 1, "20493": 0.25],
            "fx": [
                "volume": 0.78, "distOn": true, "drive": 0.35,
                "pcfOn": true, "pcfCutoff": 0.6, "pcfRes": 0.4, "pcfDepth": 0.5, "pcfType": "bandpass", "pcfPattern": 37,
                "delayOn": true, "delayTime": 3, "feedback": 0.4, "delayMix": 0.25,
                "compOn": true, "threshold": -16, "ratio": 4.0
            ],
            "song": [
                ["pattern": 0, "repeats": 2],
                ["pattern": 1, "repeats": 2]
            ],
            "arrangement": [
                "loop": true,
                "tracks": [
                    [["id": 1, "pattern": 0, "startBeat": 0.0, "durationBeats": 8.0],
                     ["id": 2, "pattern": 2, "startBeat": 12.0, "durationBeats": 4.0]],
                    [["id": 3, "pattern": 1, "startBeat": 4.0, "durationBeats": 8.0]],
                    [["id": 4, "pattern": 0, "startBeat": 0.0, "durationBeats": 16.0]],
                    []
                ]
            ]
        ]

        let data = try JSONSerialization.data(withJSONObject: webSession)
        let decoded = try RackDocumentCodec.decodeSong(data)
        XCTAssertEqual(decoded.title, "iPad Web Session")
        XCTAssertEqual(decoded.version, 6)
        XCTAssertEqual(decoded.arrangement?.mode, .song)
        XCTAssertEqual(decoded.arrangement?.tracks[0].count, 2)
        XCTAssertEqual(decoded.arrangement?.tracks[0][1].startBeat, 12.0)
        XCTAssertEqual(decoded.arrangement?.tracks[3].count, 0)

        try engine.restoreSong(decoded)
        XCTAssertEqual(engine.songState.arrangement.mode, .song)
        XCTAssertEqual(engine.songState.arrangement.tracks[0].count, 2)
        XCTAssertFalse(engine.synth1State.patterns[0].steps[0].isRest)
        XCTAssertTrue(engine.synth1State.patterns[0].steps[0].isAccent)
        XCTAssertTrue(engine.synth1State.patterns[0].steps[0].isSlide)
        XCTAssertEqual(engine.synth1State.patterns[0].steps[0].octave, 1)
        XCTAssertEqual(decoded.patterns303One[0].steps[0].gateFraction, 0.36, accuracy: 0.0001)
        XCTAssertTrue(decoded.patterns808[0].steps[1][0])
        XCTAssertTrue(decoded.patterns808[0].steps[0][0]) // accent row
        XCTAssertEqual(decoded.patterns909[0].steps[1][0], 4)
        XCTAssertEqual(decoded.parameters.first { $0.address == 0x3000 }?.value, 1)
        XCTAssertEqual(decoded.parameters.first { $0.address == 0x500d }?.value, 0.25)
        XCTAssertEqual(decoded.parameters.first { $0.address == 0x5003 }?.value, 37)
    }
}
