import XCTest
import RealtimeSupport
import RedbirdReferenceDSP
import RedbirdNativeEngine
@testable import RedbirdCore
final class NativeSequencerTests: XCTestCase {
    func testContinuousSlidesUseUpcomingSwingIntervalWithoutDroppingGate() throws {
        let samples = try RenderKernelTests.samples()
        for shuffle: Float in [0, 1] {
            let actual = try AlternativeRackAdapter(sampleRate: 48000, maxFrames: 64, samples: samples)
            let expected = try AlternativeRackAdapter(sampleRate: 48000, maxFrames: 64, samples: samples)
            actual.setParameter(.tempo, value: 120); expected.setParameter(.tempo, value: 120)
            var rack = RackPatternSnapshot(), pattern = FixedPattern(length: 2)
            pattern.setStep(0, midiNote: 36, accent: false, slide: true, rest: false)
            pattern.setStep(1, midiNote: 43, accent: false, slide: true, rest: false)
            rack.setPattern(pattern, unit: .tb303One, id: PatternID(bank: 0, slot: 0)!)
            actual.start()
            var l: Float = 0, r: Float = 0
            let second = Int(6000 * (1 + Double(shuffle) * 0.33))
            for frame in 0..<13000 {
                if frame == 0 || frame == second || frame == 12000 {
                    expected.engine.apply(DSPEvent(kind: .noteOn, value: 1, note: frame == second ? 43 : 36, flags: 2))
                }
                _ = actual.render(frameCount: 1, left: &l, right: &r, rack: &rack.storage, playing: true, bpm: 120, shuffle: shuffle)
                let sample = expected.engine.processSample()
                // Compare audible samples, including both shuffle directions and boundaries.
                XCTAssertEqual(l, sample.0, accuracy: 0.0000001, "shuffle \(shuffle), frame \(frame)")
            }
        }
    }
    func testBothBackendsKeepPlayingOldPatternUntilItsOwnLoopEnds() throws {
        let samples = try RenderKernelTests.samples()
        for backend in SoundEngineBackend.allCases {
            let changed = RenderKernel(backend: backend), baseline = RenderKernel(backend: backend)
            for kernel in [changed, baseline] { try kernel.prepare(configuration: .init(sampleRate: 48000, maxFrames: 64), samples: samples) }
            var rack = RackPatternSnapshot(), p = FixedPattern(length: 3)
            for step in 0..<3 { p.setStep(step, midiNote: 36+step*7, accent: true, slide: false, rest: false) }
            rack.setPattern(p, unit: .tb303One, id: PatternID(bank: 0, slot: 0)!)
            for kernel in [changed, baseline] {
                _ = kernel.mailbox.publishPatternSnapshot(rack)
                _ = kernel.mailbox.trySubmit(RenderCommand(kind: 1, parameter: ParameterID.tempo.rawValue, value: 120))
                _ = kernel.mailbox.trySubmit(.play(generation: kernel.mailbox.transportGeneration))
            }
            var l = [Float](repeating: 0, count: 64), r = l, comparison = l, otherR = l
            // Legacy already advances its initial tick by one sample; preserve its comparison clock.
            let firstBoundary = backend == .legacy ? 17999 : 18000
            for offset in stride(from: 0, to: firstBoundary, by: 64) {
                if offset == 512 { rack.select(unit: .tb303One, id: PatternID(bank: 0, slot: 1)!); _ = changed.mailbox.publishPatternSnapshot(rack) }
                let count = min(64, firstBoundary-offset)
                changed.render(frameCount: count, left: &l, right: &r)
                baseline.render(frameCount: count, left: &comparison, right: &otherR)
                XCTAssertEqual(Array(l.prefix(count)), Array(comparison.prefix(count)), backend.rawValue)
            }
        }
    }
}

extension NativeSequencerTests {
    // A native reference receives an independently enumerated musical schedule.
    // This catches switches that happen early, after a rest, on the wrong unit,
    // after the first trigger, or at a block boundary instead of the tick sample.
    func testPatternEngineChangesAtItsOwnLoopBoundaryIncludingFirstRest() throws {
        let samples = try RenderKernelTests.samples()
        for block in [1, 64, 1024] {
            let k = RenderKernel(backend: .cxxDirect)
            try k.prepare(configuration: .init(sampleRate: 48000, maxFrames: 1024), samples: samples)
            let expected = try XCTUnwrap(redbird_engine_create(48000, 1024))
            defer { redbird_engine_destroy(expected) }
            for parameter in DSPParameter.allCases {
                redbird_engine_set_parameter(expected, UInt32(parameter.rawValue), parameter.defaultValue)
            }
            var rack = RackPatternSnapshot()
            for (unit, length) in [(UnitID.tb303One, 3), (.tb303Two, 5)] {
                var current = FixedPattern(length: length)
                for step in 0..<length {
                    current.setStep(step, midiNote: (unit == .tb303One ? 36 : 48) + step * 2, accent: false, slide: true, rest: false)
                }
                var target = FixedPattern(length: length)
                target.engineOverride = unit == .tb303One ? .junoDCO : .wavetable
                for step in 0..<length {
                    target.setStep(step, midiNote: 65 + step * 2, accent: false, slide: true, rest: step == 0)
                }
                rack.setPattern(current, unit: unit, id: PatternID(bank: 0, slot: 0)!)
                rack.setPattern(target, unit: unit, id: PatternID(bank: 0, slot: 1)!)
            }
            _ = k.mailbox.publishPatternSnapshot(rack)
            for (id, address, value) in [(ParameterID.tempo, UInt32(0x6000), Float(120)), (.s1Engine, 0x7100, 1), (.s2Engine, 0x7200, 4), (.s1Cutoff, 0x1001, 0.37), (.s1Shape, 0x7104, 0.81), (.s2Sustain, 0x7203, 0.61)] {
                _ = k.mailbox.trySubmit(.init(kind: 1, parameter: id.rawValue, value: value))
                redbird_engine_set_parameter(expected, address, value)
            }
            _ = k.mailbox.trySubmit(.play(generation: k.mailbox.transportGeneration))
            redbird_engine_reset(expected)
            let notesOne: [Int?] = [36, 38, 40, nil, 67, 69, nil]
            let notesTwo: [Int?] = [48, 50, 52, 54, 56, nil, 67]
            var offset = 0
            while offset < 36064 {
                if offset == 6001 {
                    rack.select(unit: .tb303One, id: PatternID(bank: 0, slot: 1)!)
                    rack.select(unit: .tb303Two, id: PatternID(bank: 0, slot: 1)!)
                    _ = k.mailbox.publishPatternSnapshot(rack)
                }
                // Split at publication, but otherwise keep arbitrary block/tick crossings.
                let count = min(block, 36064 - offset, offset < 6001 ? 6001 - offset : 36064)
                var l = [Float](repeating: 0, count: count), r = l, reference = l, referenceR = l
                k.render(frameCount: count, left: &l, right: &r)
                for frame in 0..<count {
                    let clock = offset + frame
                    if clock % 6000 == 0 {
                        let tick = clock / 6000
                        if clock == 18000 {
                            redbird_engine_note_off_bass(expected, 0, 0)
                            redbird_engine_set_parameter(expected, 0x7100, 2)
                        }
                        if clock == 30000 {
                            redbird_engine_note_off_bass(expected, 1, 0)
                            redbird_engine_set_parameter(expected, 0x7200, 5)
                        }
                        for (unit, note) in [(Int32(0), notesOne[tick]), (Int32(1), notesTwo[tick])] {
                            if let note {
                                redbird_engine_trigger_bass(expected, unit, UInt8(note), 1, false, true)
                            } else {
                                redbird_engine_pause_slide_bass(expected, unit, 65)
                            }
                        }
                    }
                    redbird_engine_render(expected, 1, &reference[frame], &referenceR[frame])
                }
                guard l == reference, r == referenceR else {
                    XCTFail("Native audio schedule differs for block \(block), sample \(offset)")
                    return
                }
                let t = try XCTUnwrap(k.telemetry)
                if offset == 0 || (offset <= 18000 && offset + count > 18000) || (offset <= 30000 && offset + count > 30000) {
                    XCTAssertEqual(t.synthEngineOne, offset + count > 18000 ? .junoDCO : .mini3)
                    XCTAssertEqual(t.synthEngineTwo, offset + count > 30000 ? .wavetable : .fm2)
                }
                offset += count
            }
        }
    }

    func testStoppedSelectionPrecedesMIDIInSameBlock() throws {
        let samples = try RenderKernelTests.samples()
        for preview in [false, true] {
            for action in ["initial", "stop", "rewind"] {
                for unit in [UnitID.tb303One, .tb303Two] {
                    let actual = RenderKernel(backend: .cxxDirect), expected = RenderKernel(backend: .cxxDirect)
                    for k in [actual, expected] {
                        try k.prepare(configuration: .init(sampleRate: 48000, maxFrames: 1024), samples: samples)
                    }
                    var l = [Float](repeating: 0, count: 1024), r = l, reference = l, referenceR = l
                    if action == "stop" {
                        for k in [actual, expected] {
                            _ = k.mailbox.trySubmit(.play(generation: k.mailbox.transportGeneration))
                            k.render(frameCount: 64, left: &l, right: &r)
                            k.mailbox.requestStop()
                        }
                    }
                    var rack = RackPatternSnapshot(), p = FixedPattern()
                    p.engineOverride = .junoDCO
                    rack.setPattern(p, unit: unit, id: PatternID(bank: 0, slot: 1)!)
                    rack.select(unit: unit, id: PatternID(bank: 0, slot: 1)!)
                    _ = actual.mailbox.publishPatternSnapshot(rack)
                    let parameter: ParameterID = unit == .tb303One ? .s1Engine : .s2Engine
                    _ = expected.mailbox.trySubmit(.init(kind: 1, parameter: parameter.rawValue, value: 2))
                    // The reference changes its track engine before its note in this same
                    // block: prerendering silence would consume the native short fade.
                    for k in [actual, expected] {
                        if action == "rewind" {
                            _ = k.mailbox.trySubmit(.init(kind: 3, generation: k.mailbox.transportGeneration))
                        }
                        _ = k.mailbox.trySubmit(.init(kind: preview ? 4 : 6, unit: unit.rawValue, value: 1, integer: 60, generation: k.mailbox.transportGeneration))
                    }
                    actual.render(frameCount: 1024, left: &l, right: &r)
                    expected.render(frameCount: 1024, left: &reference, right: &referenceR)
                    XCTAssertTrue(l == reference, "Selected-pattern left audio: \(preview), \(action), \(unit)")
                    XCTAssertTrue(r == referenceR, "Selected-pattern right audio: \(preview), \(action), \(unit)")
                    XCTAssertGreaterThan(l.map(abs).max()!, 0.0001)
                    let telemetry = try XCTUnwrap(actual.telemetry)
                    XCTAssertEqual(unit == .tb303One ? telemetry.synthEngineOne : telemetry.synthEngineTwo, .junoDCO)
                }
            }
        }
    }

    func testSameEngineLaunchPreservesSlideAndBoundTrackChangesPreserveAudio() throws {
        let samples = try RenderKernelTests.samples()
        let actual = try CxxDirectAdapter(sampleRate: 48000, maxFrames: 1024, samples: samples)
        let expected = try XCTUnwrap(redbird_engine_create(48000, 1024))
        defer { redbird_engine_destroy(expected) }
        for parameter in DSPParameter.allCases {
            redbird_engine_set_parameter(expected, UInt32(parameter.rawValue), parameter.defaultValue)
        }
        actual.setParameter(.s1Engine, value: 1)
        redbird_engine_set_parameter(expected, 0x7100, 1)
        actual.start()
        redbird_engine_reset(expected)
        var rack = RackPatternSnapshot(), pattern = FixedPattern(length: 3)
        pattern.engineOverride = .mini3
        for step in 0..<3 {
            pattern.setStep(step, midiNote: 36 + step * 7, accent: false, slide: true, rest: false)
        }
        for slot in [0, 1] {
            rack.setPattern(pattern, unit: .tb303One, id: PatternID(bank: 0, slot: slot)!)
        }
        var l = [Float](repeating: 0, count: 1024), r = l, reference = l, referenceR = l
        var offset = 0
        while offset < 25000 {
            if offset == 6001 {
                rack.select(unit: .tb303One, id: PatternID(bank: 0, slot: 1)!)
                actual.setParameter(.s1Engine, value: 4)
            }
            let count = min(1024, 25000 - offset, offset < 6001 ? 6001 - offset : 25000)
            _ = actual.render(frameCount: count, left: &l, right: &r, rack: &rack.storage, playing: true, bpm: 120, shuffle: 0)
            for frame in 0..<count {
                let clock = offset + frame
                if clock % 6000 == 0 {
                    let notes = [36, 43, 50, 36, 43]
                    redbird_engine_trigger_bass(expected, 0, UInt8(notes[clock / 6000]), 1, false, true)
                }
                redbird_engine_render(expected, 1, &reference[frame], &referenceR[frame])
            }
            XCTAssertTrue(l.prefix(count).elementsEqual(reference.prefix(count)), "Slide changed at sample \(offset)")
            XCTAssertTrue(r.prefix(count).elementsEqual(referenceR.prefix(count)), "Slide changed at sample \(offset)")
            XCTAssertEqual(actual.activeEngine(unit: 0), .mini3)
            offset += count
        }
    }
}


extension NativeSequencerTests {
    func testScopeDisabledEnabledAndUnconsumedFramesPreserveIntegratedAudio() throws {
        let samples = try RenderKernelTests.samples()
        let kernels = (0..<3).map { _ in RenderKernel(backend: .cxxDirect) }
        for k in kernels { try k.prepare(configuration: .init(sampleRate: 48000, maxFrames: 128), samples: samples) }
        kernels[1].setScopeEnabled(unit: 0, enabled: true)
        kernels[1].setScopeEnabled(unit: 1, enabled: true)
        kernels[2].setScopeEnabled(unit: 0, enabled: true)
        kernels[2].setScopeEnabled(unit: 1, enabled: true)
        var rack = RackPatternSnapshot()
        for mode in 0..<6 {
            for unit in [UnitID.tb303One, .tb303Two] {
                var p = FixedPattern(length: unit == .tb303One ? 1 : 2)
                p.engineOverride = SynthEngineKind(rawValue: mode)
                p.setStep(0, midiNote: 48 + mode, accent: true, slide: false, rest: false)
                rack.setPattern(p, unit: unit, id: PatternID(bank: 0, slot: mode)!)
            }
        }
        var l = [Float](repeating: 0, count: 128), r = l, expectedL = l, expectedR = l
        var frame = RedbirdScopeFrame(), copied = 0
        for k in kernels {
            _ = k.mailbox.publishPatternSnapshot(rack)
            _ = k.mailbox.trySubmit(.play(generation: k.mailbox.transportGeneration))
        }
        for b in 0..<1200 {
            if b % 160 == 0 {
                let mode = (b / 160) % 6
                for unit in [UnitID.tb303One, .tb303Two] { rack.select(unit: unit, id: PatternID(bank: 0, slot: mode)!) }
                for k in kernels { _ = k.mailbox.publishPatternSnapshot(rack) }
            }
            if b == 800 || b == 900 {
                kernels[1].setScopeEnabled(unit: 0, enabled: b == 900)
                kernels[1].setScopeEnabled(unit: 1, enabled: b == 900)
            }
            if b == 1000 { for k in kernels { _ = k.mailbox.trySubmit(.init(kind: 8, generation: k.mailbox.transportGeneration)) } }
            kernels[0].render(frameCount: 128, left: &expectedL, right: &expectedR)
            for k in kernels.dropFirst() {
                k.render(frameCount: 128, left: &l, right: &r)
                XCTAssertEqual(l, expectedL, "Scope altered left audio at block \(b)")
                XCTAssertEqual(r, expectedR, "Scope altered right audio at block \(b)")
            }
            if b % 20 == 0, kernels[1].copyScope(unit: 0, into: &frame) { copied += 1 }
            // Kernel 2 deliberately never consumes: producer must drop/replace frames.
        }
        XCTAssertGreaterThan(copied, 10)
    }

    func testMaterializedLoopPreservesLegacySlideAndUnsupportedBackendsSilenceFreeNotes() throws {
        let samples = try RenderKernelTests.samples()
        let actual = try CxxDirectAdapter(sampleRate: 48000, maxFrames: 1024, samples: samples)
        let reference = try XCTUnwrap(redbird_engine_create(48000, 1024))
        defer { redbird_engine_destroy(reference) }
        for parameter in DSPParameter.allCases {
            redbird_engine_set_parameter(reference, UInt32(parameter.rawValue), parameter.defaultValue)
        }
        actual.setParameter(.s1Engine, value: 1)
        redbird_engine_set_parameter(reference, 0x7100, 1)
        var legacy = TB303Pattern(stepCount: 2, engineOverride: .mini3)
        legacy.steps[0] = TB303Step(stepIndex: 0, note: 0, octave: 0, isAccent: false, isSlide: true, isRest: false)
        legacy.steps[1] = TB303Step(stepIndex: 1, note: 7, octave: 0, isAccent: false, isSlide: true, isRest: false)
        var fixed = FixedPattern(length: 2); fixed.engineOverride = .mini3
        fixed.setStep(0, midiNote: 36, accent: false, slide: true, rest: false)
        fixed.setStep(1, midiNote: 43, accent: false, slide: true, rest: false)
        var rack = RackPatternSnapshot()
        rack.setPattern(fixed, unit: .tb303One, id: PatternID(bank: 0, slot: 0)!)
        rack.setSynthPattern(try FixedSynthPattern(pattern: legacy), unit: .tb303One, id: PatternID(bank: 0, slot: 0)!)
        actual.start(); redbird_engine_reset(reference)
        var l = [Float](repeating: 0, count: 1024), r = l, expL = l, expR = l
        var token: UInt64 = 0
        for sample in 0..<18000 {
            if sample == 7000 {
                let materialized = FreeSynthPatternEditing.materialize(legacy)
                rack.setSynthPattern(try FixedSynthPattern(pattern: materialized), unit: .tb303One, id: PatternID(bank: 0, slot: 0)!)
            }
            _ = actual.render(frameCount: 1, left: &l, right: &r, rack: &rack.storage, playing: true, bpm: 120, shuffle: 0)
            if sample == 0 {
                redbird_engine_trigger_bass(reference, 0, 36, 1, false, true)
                token = redbird_engine_legacy_synth_token(reference, 0)
            } else if sample == 6000 {
                redbird_engine_trigger_bass(reference, 0, 43, 1, false, true)
                token = redbird_engine_legacy_synth_token(reference, 0)
            } else if sample == 12000 {
                redbird_engine_note_off_bass(reference, 0, 0)
                token = redbird_engine_note_on_synth(reference, 0, 36, 1, false, token)
            }
            redbird_engine_render(reference, 1, &expL, &expR)
            XCTAssertEqual(l[0], expL[0], accuracy: 1e-6, "sample \(sample)")
        }
        for backend in SoundEngineBackend.allCases {
            XCTAssertEqual(backend.supportsFreeSynthNotes, backend == .cxxDirect)
        }
    }
}

