import XCTest
import RedbirdCore
@testable import Redbird

@MainActor final class FactorySongTests: XCTestCase {
    func testDefaultDrumFadersStartAtMatchingUnityGain() throws {
        guard case let .legacy(song)=try FactorySongPreset.redbirdDefault.load() else { return XCTFail("Legacy default expected") }
        XCTAssertEqual(song.tr808Volume,1)
        XCTAssertEqual(song.tr909Volume,1,"The default909 must not start10dB below808")
    }
    func testRBSDrumControlsFollowTheOriginalControllerOrder() throws {
        guard case let .legacy(song) = try FactorySongPreset.redbirdDefault.load() else {
            return XCTFail("Legacy template expected")
        }
        XCTAssertEqual(song.tr909Accent, 32.0 / 127)
        XCTAssertEqual(song.tr909FlamTime, 64.0 / 127)
        XCTAssertEqual(song.tr909BdLevel, 100.0 / 127)
        XCTAssertEqual(song.tr909SdLevel, 100.0 / 127)
    }

    func testBothBundledSongsLoadTheirBanksSoundAndEffects() throws {
        XCTAssertEqual(FactorySongPreset.allCases.count, 7)
        for preset in [FactorySongPreset.redbirdDefault, .silentDefault] {
            guard case let .legacy(song) = try preset.load() else { return XCTFail("Legacy template expected") }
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
    func testFiveNewFactorySongsLoadCompleteEditableNativeArrangements() throws {
        let additions = FactorySongPreset.allCases.filter { ![.redbirdDefault, .silentDefault].contains($0) }
        XCTAssertEqual(additions.count, 5)
        var tempos = Set<Double>(), kinds = Set<SynthEngineKind>()
        for preset in additions {
            let engine = AudioEngine(startDevice: false, startPolling: false)
            defer { engine.shutdown() }
            engine.documentURL = URL(fileURLWithPath: "/tmp/user-song.redbirdsong")
            engine.synth1State.synthPatch.kind = .wavetable
            engine.clock.shuffle = 0.6
            try engine.loadFactorySong(preset)
            XCTAssertNil(engine.documentURL)
            XCTAssertFalse(engine.clock.isPlaying)
            XCTAssertEqual(engine.documentTitle, preset.title)
            let document = engine.songDocument(title: preset.title)
            try document.validate()
            XCTAssertEqual(try RackDocumentCodec.decodeSong(JSONEncoder().encode(document)), document)
            tempos.insert(engine.clock.bpm)
            kinds.insert(engine.synth1State.synthPatch.kind); kinds.insert(engine.synth2State.synthPatch.kind)
            for bank in [document.patterns303One, document.patterns303Two] {
                XCTAssertEqual(bank.count, 32)
                XCTAssertEqual(bank[0].durationBeats, 16)
                XCTAssertNotEqual(bank[0], bank[1], "A2 must be an authored variation")
                XCTAssertNotEqual(bank[0], bank[2], "A3 must be an authored variation")
                XCTAssertNotEqual(bank[0], bank[3], "A4 must be an authored variation")
            }
            XCTAssertTrue(document.patterns808[0].steps.flatMap { $0 }.contains(true))
            XCTAssertTrue(document.patterns909[0].steps.flatMap { $0 }.contains { $0 > 0 })
        }
        XCTAssertEqual(tempos.count, 5)
        XCTAssertEqual(kinds.count, SynthEngineKind.allCases.count)
    }
    func testNewFactorySongsRenderAudibleBoundedStereoAndDistinctGrooves() throws {
        var signatures = Set<Int>()
        for preset in FactorySongPreset.allCases.dropFirst(2) {
            let engine = AudioEngine(startDevice: false, startPolling: false)
            defer { engine.shutdown() }
            try engine.loadFactorySong(preset)
            engine.startPlayback()
            let frames = Int(48000 * 60 / engine.clock.bpm * 16)
            var left = [Float](repeating: 0, count: frames), right = left
            engine.renderOffline(frameCount: frames, left: &left, right: &right)
            var energy = 0.0, stereoDifference = 0.0, peak: Float = 0
            for i in 0..<frames {
                let l = left[i], r = right[i]
                XCTAssertTrue(l.isFinite && r.isFinite)
                energy += Double(l*l+r*r)*0.5
                stereoDifference += Double((l-r)*(l-r))
                peak = max(peak, abs(l), abs(r))
            }
            let rms = sqrt(energy/Double(frames))
            XCTAssertGreaterThan(rms, 0.01, "\(preset.title) must have an audible full groove")
            XCTAssertLessThan(rms, 0.35, "Leave headroom in the demo mix")
            XCTAssertLessThanOrEqual(peak, 0.8912509)
            XCTAssertGreaterThan(stereoDifference, 0.01)
            signatures.insert(Int(energy.rounded()))
        }
        XCTAssertEqual(signatures.count, 5)
    }
    func testAuthored303PartsKeepTheirRegisterAndHarmony() throws {
        guard case let .native(acid) = try FactorySongPreset.neonAcid.load(),
              case let .native(dub) = try FactorySongPreset.echoHarbour.load() else { return XCTFail("Native compositions expected") }
        XCTAssertEqual(acid.patterns303One[0].steps[0].midiNoteNumber, 36)
        XCTAssertEqual(acid.patterns303One[0].steps[3].midiNoteNumber, 48)
        XCTAssertEqual(acid.patterns303One[0].steps[6].midiNoteNumber, 43)
        XCTAssertEqual(dub.patterns303One[0].steps[0].midiNoteNumber, 38)
        XCTAssertEqual(dub.patterns303One[0].steps[6].midiNoteNumber, 45)
        XCTAssertEqual(dub.patterns303One[0].steps[48].midiNoteNumber, 45)
        guard case let .native(electro) = try FactorySongPreset.voltageSteps.load() else { return XCTFail("Native composition expected") }
        XCTAssertEqual(electro.patterns303Two[0].steps[0].midiNoteNumber, 48)
        XCTAssertEqual(electro.patterns303Two[0].steps[2].midiNoteNumber, 55)
        XCTAssertEqual(electro.patterns303Two[0].steps[5].midiNoteNumber, 51)
    }
    func testDefaultDemoUsesBundledCatalogAndSilentReplacesEditedSteps() throws {
        guard case let .legacy(song) = try FactorySongPreset.redbirdDefault.load() else { return XCTFail("Legacy template expected") }
        XCTAssertEqual(DefaultSongs.loadDefaultSong()?.synth1Patterns, song.synth1Patterns)
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        engine.tr808State.patterns[31].steps[0][0] = true
        engine.tr909State.patterns[31].steps[0][0] = 3
        try engine.loadFactorySong(.silentDefault)
        guard case let .legacy(silent) = try FactorySongPreset.silentDefault.load() else { return XCTFail("Legacy template expected") }
        XCTAssertEqual(engine.tr808State.patterns, silent.tr808Patterns)
        XCTAssertEqual(engine.tr909State.patterns, silent.tr909Patterns)
    }
}
