import XCTest
import RedbirdCore
@testable import Redbird

@MainActor final class SettingsAndDocumentTests: XCTestCase {
    func testCustomPCFSurvivesSongRestorationAndOwnerReplacement() throws {
        let a = AudioEngine(startDevice: false, startPolling: false)
        let b = AudioEngine(startDevice: false, startPolling: false)
        defer { a.shutdown(); b.shutdown() }
        a.restoreMixer(nil) // Exercise the legacy document contract explicitly.
        var configuration = PCFConfiguration(); configuration.mode = .custom
        configuration.resize(to: 64); configuration.steps[12] = 0.93
        configuration.maximumResonance = 0.4
        a.fxState.pcfConfiguration = configuration
        let song = a.songDocument(title: "Custom PCF")
        XCTAssertEqual(song.version, 4)
        XCTAssertEqual(song.pcfConfiguration, configuration)
        try b.restoreSong(RackDocumentCodec.decodeSong(RackDocumentCodec.encode(song)))
        XCTAssertEqual(b.fxState.pcfConfiguration, configuration)
        try b.reconfigure(sampleRate: 48000)
        XCTAssertEqual(b.songDocument(title: "Custom PCF").pcfConfiguration, configuration)
        configuration.mode = .classic; a.fxState.pcfConfiguration = configuration
        XCTAssertEqual(a.songDocument(title: "Classic with retained Custom").pcfConfiguration?.steps, configuration.steps)
    }
    func testVersionTwoFreeNotesRoundTripAndInvalidNotesNeverMutateHost() throws {
        let host = AudioEngine(startDevice: false, startPolling: false)
        let target = AudioEngine(startDevice: false, startPolling: false)
        defer { host.shutdown(); target.shutdown() }
        host.restoreMixer(nil) // Exercise the legacy document contract explicitly.
        host.synth1State.currentPattern.freeNotes = [.init(id: 4, midiNote: 72, startBeat: 0.137, durationBeats: 0.611)]
        host.synth1State.currentPattern.engineOverride = .supersaw
        host.synth2State.currentPattern.freeNotes = []
        let doc = host.songDocument(title: "Free")
        XCTAssertEqual(doc.version, 2)
        let decoded = try RackDocumentCodec.decodeSong(RackDocumentCodec.encode(doc))
        try target.restoreSong(decoded)
        XCTAssertEqual(target.songDocument(title: "Free"), doc)
        let pattern = host.patternDocument(unit: 0)
        XCTAssertEqual(pattern.version, 2)
        try target.restorePattern(RackDocumentCodec.decodePattern(RackDocumentCodec.encode(pattern)), unit: 1)
        XCTAssertEqual(target.synth2State.currentPattern, host.synth1State.currentPattern)
        let before = target.songDocument(title: "Free")
        var bad = doc; bad.patterns303One[0].freeNotes![0].durationBeats = 0
        XCTAssertThrowsError(try target.restoreSong(bad))
        XCTAssertThrowsError(try RackDocumentCodec.decodeSong(JSONEncoder().encode(bad)))
        XCTAssertEqual(target.songDocument(title: "Free"), before)
        var badPattern = pattern; badPattern.bass!.freeNotes![0].id = 0
        XCTAssertThrowsError(try target.restorePattern(badPattern, unit: 0))
        XCTAssertThrowsError(try RackDocumentCodec.decodePattern(JSONEncoder().encode(badPattern)))
        XCTAssertEqual(target.songDocument(title: "Free"), before)
        bad = doc; bad.version = 1
        XCTAssertThrowsError(try target.restoreSong(bad))
        bad.version = 99
        XCTAssertThrowsError(try target.restoreSong(bad))
        XCTAssertEqual(target.songDocument(title: "Free"), before)
    }

    func testPatternEngineRoundTripsAndMissingEngineIsUnbound() throws {
        let source = AudioEngine(startDevice: false, startPolling: false)
        let target = AudioEngine(startDevice: false, startPolling: false)
        defer { source.shutdown(); target.shutdown() }
        target.restoreMixer(nil) // Exercise the legacy document contract explicitly.
        let before = target.songDocument(title: "Pattern engine")
        var songJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: RackDocumentCodec.encode(before)) as? [String: Any])
        var bank = try XCTUnwrap(songJSON["patterns303One"] as? [[String: Any]])
        bank[0]["engineOverride"] = 2 // Juno DCO
        songJSON["patterns303One"] = bank
        let decoded = try RackDocumentCodec.decodeSong(JSONSerialization.data(withJSONObject: songJSON))
        try source.restoreSong(decoded)
        let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: RackDocumentCodec.encode(source.songDocument(title: "Pattern engine"))) as? [String: Any])
        let savedBank = try XCTUnwrap(saved["patterns303One"] as? [[String: Any]])
        XCTAssertEqual(savedBank[0]["engineOverride"] as? Int, 2)
        XCTAssertNil(savedBank[1]["engineOverride"])
        XCTAssertEqual(decoded.version, 1)
        XCTAssertEqual(decoded.patterns303One[0].engineOverride, .junoDCO)
        XCTAssertNil(decoded.patterns303One[1].engineOverride)
        XCTAssertNil(try RackDocumentCodec.decodePattern(RackDocumentCodec.encode(RackPatternDocument(bass: .empty()))).bass?.engineOverride)

        var patternJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: RackDocumentCodec.encode(RackPatternDocument(bass: decoded.patterns303One[0]))) as? [String: Any])
        var bassJSON = try XCTUnwrap(patternJSON["bass"] as? [String: Any])
        bassJSON["engineOverride"] = 2
        patternJSON["bass"] = bassJSON
        let pattern = try RackDocumentCodec.decodePattern(JSONSerialization.data(withJSONObject: patternJSON))
        try source.restorePattern(pattern, unit: 1)
        let savedPattern = try XCTUnwrap(JSONSerialization.jsonObject(with: RackDocumentCodec.encode(source.patternDocument(unit: 1))) as? [String: Any])
        XCTAssertEqual((savedPattern["bass"] as? [String: Any])?["engineOverride"] as? Int, 2)

        bank[0]["engineOverride"] = 99
        songJSON["patterns303One"] = bank
        XCTAssertThrowsError(try target.restoreSong(RackDocumentCodec.decodeSong(JSONSerialization.data(withJSONObject: songJSON)))) { error in
            XCTAssertTrue(error.localizedDescription.contains("99"))
        }
        bassJSON["engineOverride"] = 99
        patternJSON["bass"] = bassJSON
        XCTAssertThrowsError(try target.restorePattern(RackDocumentCodec.decodePattern(JSONSerialization.data(withJSONObject: patternJSON)), unit: 0))
        XCTAssertEqual(target.songDocument(title: "Pattern engine"), before)
    }

    func testFactorySongsAndNewPatternsAreUnbound() throws {
        XCTAssertNil(TB303Pattern().engineOverride)
        XCTAssertNil(TB303Pattern.empty().engineOverride)
        for preset in FactorySongPreset.allCases {
            let song = try preset.load()
            XCTAssertTrue((song.synth1Patterns + song.synth2Patterns).allSatisfy { $0.engineOverride == nil })
        }
    }

    func testOldSettingsMigrateToNeutralFiltersAndMiddlePeakProtection() throws {
        let old = try JSONSerialization.jsonObject(with: JSONEncoder().encode(SettingsProfile())) as! [String: Any]
        let migrated = try JSONDecoder().decode(SettingsProfile.self, from: JSONSerialization.data(withJSONObject: old.filter { !["peakProtection", "synthFilterSlopes", "synthResonanceScales", "synthCharacters"].contains($0.key) }))
        let stored = try JSONSerialization.jsonObject(with: JSONEncoder().encode(migrated)) as! [String: Any]
        XCTAssertEqual(stored["peakProtection"] as? Double, 0.5)
        XCTAssertEqual(stored["synthFilterSlopes"] as? [Int], Array(repeating: 24, count: 6))
        XCTAssertEqual(stored["synthResonanceScales"] as? [Double], Array(repeating: 1, count: 6))
        XCTAssertEqual(migrated.synthCharacters, SettingsProfile().synthCharacters)
    }

    func testSettingsSurviveReloadAndRejectCorruptProfile() throws {
        let name = "SettingsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let store = SettingsStore(defaults: defaults)
        store.profile.peakProtection = 0.72
        store.profile.synthFilterSlopes[2] = 12
        store.profile.synthCharacters[2].waveSkew = -0.35
        store.profile.synthCharacters[2].analogDrift = 0.7
        store.profile.synthCharacters[2].filterAfterVCA = true
        store.profile.synthResonanceScales[2] = 0.85
        store.profile.unitTrims[2] = 4.5
        store.profile.bassRanges[1] = .init(minimum: 0.2, maximum: 0.7)
        store.profile.midiChannel = 9
        XCTAssertEqual(SettingsStore(defaults: defaults).profile, store.profile)
        defaults.set(Data("broken".utf8), forKey: SettingsStore.storageKey)
        XCTAssertEqual(SettingsStore(defaults: defaults).profile, .init())
    }
    func testFilterSettingsValidateAndRepublishAfterOwnerReplacement() throws {
        var profile = SettingsProfile()
        profile.peakProtection = 0.7
        profile.synthFilterSlopes[2] = 12
        profile.synthResonanceScales[2] = 1.2
        profile.synthCharacters[2].waveSkew = -0.35
        profile.synthCharacters[2].analogDrift = 0.7
        profile.synthCharacters[2].filterAfterVCA = true
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        engine.applySettings(profile)
        try engine.reconfigure(sampleRate: 48000)
        var parameters: [UInt32: Float] = [:]
        while let c = engine.controller.mailbox.pop() {
            if c.storage.kind == 1 { parameters[c.storage.parameter] = c.storage.value }
        }
        XCTAssertEqual(parameters[ParameterID.peakProtection.rawValue], 0.7)
        XCTAssertEqual(parameters[ParameterID.slopeEngineJunoDCO.rawValue], 12)
        XCTAssertEqual(parameters[ParameterID.resonanceEngineJunoDCO.rawValue], 1.2)
        XCTAssertEqual(parameters[ParameterID.waveSkewJunoDCO.rawValue], -0.35)
        XCTAssertEqual(parameters[ParameterID.analogDriftJunoDCO.rawValue], 0.7)
        XCTAssertEqual(parameters[ParameterID.filterOrderJunoDCO.rawValue], 1)
        profile.peakProtection = .nan; XCTAssertFalse(profile.isValid)
        profile.peakProtection = 0.7; profile.synthFilterSlopes[0] = 18; XCTAssertFalse(profile.isValid)
        profile.synthFilterSlopes[0] = 24; profile.synthResonanceScales[0] = 1.6; XCTAssertFalse(profile.isValid)
    }
    func testRangeConstrainsModelAndController() {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        var profile = SettingsProfile()
        profile.bassRanges[1] = .init(minimum: 0.2, maximum: 0.7)
        engine.applySettings(profile)
        engine.synth1State.cutoff = 0.95
        XCTAssertEqual(engine.synth1State.cutoff, 0.7)
        engine.synth2State.cutoff = 0.01
        XCTAssertEqual(engine.synth2State.cutoff, 0.2)
        engine.shutdown()
    }
    func testSettingsRemainLiveAfterDeviceReconfiguration() throws {
        let name = "SettingsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let store = SettingsStore(defaults: defaults)
        let engine = AudioEngine(startDevice: false, startPolling: false, settings: store)
        defer { engine.shutdown() }
        try engine.reconfigure(sampleRate: 48000)
        store.profile.bassRanges[1] = .init(minimum: 0.1, maximum: 0.3)
        engine.synth1State.cutoff = 0.8
        XCTAssertEqual(engine.synth1State.cutoff, 0.3)
        XCTAssertNotNil(engine.controller.parameterLimits[.s1Cutoff])
    }
    func testOwnerReplacementPreservesAllCommonControlsThroughBound303AndStaleModernTarget() throws {
        let paths: [ReferenceWritableKeyPath<TB303State, Float>] = [\.tune, \.cutoff, \.resonance, \.envMod, \.decay, \.accent]
        let ids: [[ParameterID]] = [[.s1Tune,.s1Cutoff,.s1Resonance,.s1EnvMod,.s1Decay,.s1Accent], [.s2Tune,.s2Cutoff,.s2Resonance,.s2EnvMod,.s2Decay,.s2Accent]]
        let values: [Float] = [0.91,0.95,0.93,0.94,0.92,0.96]
        for modernTarget in [false, true] {
            let host = AudioEngine(startDevice: false, startPolling: false)
            defer { host.shutdown() }
            var settings = SettingsProfile()
            settings.bassRanges = Array(repeating: .init(minimum: 0.2, maximum: 0.3), count: 6)
            settings.unitTrims = [1.1,1.2,1.3,1.4]
            host.applySettings(settings)
            let states = [host.synth1State, host.synth2State]
            for state in states { state.engineKind = .fm2 }
            renderAndPoll(host)
            for state in states {
                for j in paths.indices { state[keyPath: paths[j]] = values[j] }
                state.currentPattern.engineOverride = .tb303
            }
            renderAndPoll(host)
            for state in states { XCTAssertEqual(state.effectiveEngineKind, .tb303) }
            if modernTarget {
                host.startPlayback()
                renderAndPoll(host)
                for state in states {
                    state.selectedPatternInBank = 1
                    state.currentPattern.engineOverride = .wavetable
                    XCTAssertEqual(state.effectiveEngineKind, .tb303, "Selected modern target has not rendered yet")
                }
            }
            try host.reconfigure(sampleRate: 48000)
            // Read the actual commands destined for the replacement, then put them
            // back so subsequent renderer/telemetry checks exercise the same state.
            var commands: [RenderCommand] = []
            while let command = host.controller.mailbox.pop() { commands.append(command) }
            let commonCommands = commands.filter { $0.storage.kind == 1 }
            for (unit, state) in states.enumerated() {
                for j in paths.indices {
                    XCTAssertEqual(state[keyPath: paths[j]], values[j], "Stored unit \(unit) control \(j), modernTarget=\(modernTarget)")
                    let published = commonCommands.filter { $0.storage.parameter == ids[unit][j].rawValue }.last
                    XCTAssertEqual(published?.storage.value, values[j], "Replacement command unit \(unit) control \(j)")
                    XCTAssertEqual(host.controller.parameterLimits[ids[unit][j]], settings.bassRanges[j])
                }
            }
            for (i, id) in [ParameterID.trim303One,.trim303Two,.trim808,.trim909].enumerated() {
                XCTAssertEqual(commonCommands.last { $0.storage.parameter == id.rawValue }?.storage.value, settings.unitTrims[i])
            }
            for command in commands { XCTAssertTrue(host.controller.mailbox.trySubmit(command)) }
            renderAndPoll(host)
            let revision = try XCTUnwrap(host.synthScopeSource.telemetry).acceptedRevision
            for _ in 0..<10 { host.pollTelemetry() }
            renderAndPoll(host)
            XCTAssertEqual(host.synthScopeSource.telemetry?.acceptedRevision, revision, "Presentation cannot submit sound commands")
            if modernTarget {
                for state in states { XCTAssertEqual(state.effectiveEngineKind, .wavetable) }
            } else {
                for state in states { state.currentPattern.engineOverride = nil }
                renderAndPoll(host)
                for state in states {
                    XCTAssertEqual(state.effectiveEngineKind, .fm2)
                    for j in paths.indices { XCTAssertEqual(state[keyPath: paths[j]], values[j], "Returning to the track sound preserves every control") }
                    state.currentPattern.engineOverride = .tb303
                }
                renderAndPoll(host)
                for state in states {
                    for j in paths.indices { state[keyPath: paths[j]] = 0.8; XCTAssertEqual(state[keyPath: paths[j]], 0.3) }
                }
                for (unit, state) in states.enumerated() {
                    for id in ids[unit] { host.controller.setParameter(id, value: 0.99) }
                    state.currentPattern.engineOverride = nil
                }
                var edits: [UInt32: Float] = [:]
                while let command = host.controller.mailbox.pop() { edits[command.storage.parameter] = command.storage.value }
                for unit in 0..<2 { for id in ids[unit] { XCTAssertEqual(edits[id.rawValue], 0.3) } }
                renderAndPoll(host)
                for state in states { XCTAssertEqual(state.effectiveEngineKind, .fm2) }
            }
        }
    }
    private func renderAndPoll(_ host: AudioEngine) {
        var left = [Float](repeating: 0, count: 64), right = left
        host.renderOffline(frameCount: 64, left: &left, right: &right)
        host.pollTelemetry()
    }
    func testSongRoundtripAllBanksParametersAndSelections() throws {
        let source = AudioEngine(startDevice: false, startPolling: false)
        let target = AudioEngine(startDevice: false, startPolling: false)
        defer { source.shutdown(); target.shutdown() }
        for i in 0..<32 {
            for state in [source.synth1State, source.synth2State] {
                var pattern = TB303Pattern.empty()
                pattern.stepCount = i % 16 + 1; pattern.isTriplet = i % 2 == 0
                for j in 0..<16 {
                    pattern.steps[j].note = (i + j) % 13
                    pattern.steps[j].isUp = i % 3 == 0; pattern.steps[j].isDown = i % 5 == 0
                    pattern.steps[j].isAccent = j % 2 == 0; pattern.steps[j].isSlide = j % 3 == 0
                    pattern.steps[j].isRest = j % 4 == 0
                }
                state.patterns[i] = pattern
            }
            var eight = TR808Pattern(), nine = TR909Pattern()
            eight.stepCount = i % 16 + 1; nine.stepCount = i % 16 + 1
            eight.isTriplet = i % 2 == 0; nine.isTriplet = i % 3 == 0
            for instrument in 0..<12 { for step in 0..<16 {
                eight.steps[instrument][step] = (i + instrument + step) % 3 == 0
                nine.steps[instrument][step] = UInt8((i + instrument + step) % 4)
            } }
            source.tr808State.patterns[i] = eight; source.tr909State.patterns[i] = nine
        }
        for (i, binding) in source.parameterBindings().enumerated() {
            let value: Float
            switch binding.id {
            case .tempo: value = 173
            case .fxDelaySteps: value = 7
            case .fxPcfPattern: value = 42
            default: value = binding.id.nativeParameter!.isDiscrete ? 0 : Float((i * 7) % 101) / 100
            }
            binding.write(value)
        }
        source.synth1State.pcfOn = true; source.tr909State.compOn = true
        source.synth1State.patterns[31].steps[15].isSlide = true
        source.tr909State.patterns[29].steps[11][15] = 3
        source.synth2State.selectedBank = 3
        source.synth2State.selectedPatternInBank = 7
        source.tr808State.bdDecay = 0.123
        source.clock.bpm = 173
        let before = source.songDocument(title: "Test")
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).rb338song")
        defer { try? FileManager.default.removeItem(at: file) }
        try RackDocumentCodec.write(before, to: file)
        let data = try Data(contentsOf: file)
        try target.restoreSong(RackDocumentCodec.decodeSong(data))
        XCTAssertEqual(target.songDocument(title: "Test"), before)
        XCTAssertEqual(before.parameters.count, 119)
    }
    func testInvalidSongIsRejectedBeforeMutation() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        let before = engine.songDocument(title: "Test")
        var invalid = before
        invalid.patterns808[0].steps = []
        XCTAssertThrowsError(try engine.restoreSong(invalid))
        XCTAssertEqual(engine.songDocument(title: "Test"), before)
        invalid = before
        invalid.parameters[0].value = .nan
        XCTAssertThrowsError(try engine.restoreSong(invalid))
        XCTAssertEqual(engine.songDocument(title: "Test"), before)
    }
    func testUnknownVersionDuplicateParametersAndExclusiveRoutesAreRejected() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        engine.restoreMixer(nil) // Exercise the legacy document contract explicitly.
        let before = engine.songDocument(title: "Test")
        var bad = before
        bad.version = 99
        XCTAssertThrowsError(try RackDocumentCodec.decodeSong(RackDocumentCodec.encode(bad)))
        bad = before; bad.parameters[1] = bad.parameters[0]
        XCTAssertThrowsError(try engine.restoreSong(bad))
        bad = before
        for address: UInt32 in [0x100d, 0x200d] {
            let i = try XCTUnwrap(bad.parameters.firstIndex { $0.address == address })
            bad.parameters[i].value = 1
        }
        XCTAssertThrowsError(try engine.restoreSong(bad))
        XCTAssertEqual(engine.songDocument(title: "Test"), before)
        var pattern = engine.patternDocument(unit: 3)
        pattern.drum909?.steps[0][0] = 4
        XCTAssertThrowsError(try RackDocumentCodec.decodePattern(RackDocumentCodec.encode(pattern)))
    }
    func testPatternRoundtripAndIncompatibleLoad() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        engine.tr808State.patterns[0].steps[1][9] = true
        let pattern = engine.patternDocument(unit: 2)
        let decoded = try RackDocumentCodec.decodePattern(RackDocumentCodec.encode(pattern))
        XCTAssertEqual(pattern, decoded)
        XCTAssertThrowsError(try engine.restorePattern(decoded, unit: 3))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("Test.rb338pattern")
        try RackDocumentCodec.write(pattern, to: file)
        XCTAssertEqual(try RackDocumentCodec.decodePattern(Data(contentsOf: file)), pattern)
    }
}
