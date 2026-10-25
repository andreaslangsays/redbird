import XCTest
import RedbirdNativeEngine
import RedbirdReferenceDSP
import RedbirdCore

final class RedbirdNativeEngineTests: XCTestCase {
    func testHostControlEncodingPreservesAllOriginalControllerCodes() {
        for code in 0..<128 {
            XCTAssertEqual(OriginalInstrumentControls.encoded(Float(code)/127),UInt8(code))
        }
        XCTAssertNil(OriginalInstrumentControls.encoded(.nan))
        XCTAssertEqual(OriginalInstrumentControls.bassTuningText(0),"-12 st")
        XCTAssertEqual(OriginalInstrumentControls.bassTuningText(0.5),"0 st")
        XCTAssertEqual(OriginalInstrumentControls.bassTuningText(1),"+12 st")
    }
    func testOriginalBassTransposeHasSemitoneStepsAndCenterDeadband() {
        let expected:[Int32]=[-12,-12,-11,-10,-9,-8,-7,-6,-5,-4,-3,-2,-1,0,0,0,0,0,0,1,2,3,4,5,6,7,8,9,10,11,12,12]
        for code in 0..<128 { XCTAssertEqual(redbird_control_bass_transpose(Int32(code)),expected[code >> 2]) }
    }
    func testOriginalPitchedDrumControlRanges() {
        for (unit,low,high) in [(Int32(2),UInt16(203),UInt16(321)),(Int32(3),UInt16(188),UInt16(346))] {
            XCTAssertEqual(redbird_control_pitch_step(unit,0),low)
            XCTAssertEqual(redbird_control_pitch_step(unit,64),256)
            XCTAssertEqual(redbird_control_pitch_step(unit,127),high)
        }
    }
    func testOriginalDrumLevelUsesSquaredSevenBitControl() {
        for code in 0..<128 {
            let x=Float(code)/127
            XCTAssertEqual(redbird_control_level_gain(x),x*x,accuracy:0.000001)
        }
    }
    func testOriginalMixerUsesLogarithmicSevenBitControl() {
        // Independent original initializer values, not a second implementation.
        let landmarks: [(Int, Float)] = [(0,0), (1,0.0046891141682863235),
            (32,0.01754189096391201), (64,0.06847710907459259),
            (96,0.2673095166683197), (102,0.3450760841369629), (127,1)]
        for (code, gain) in landmarks {
            XCTAssertEqual(redbird_control_mixer_gain(Float(code)/127),gain,accuracy:1e-7)
        }
        var previous: Float = 0
        for code in 1...127 {
            let gain = redbird_control_mixer_gain(Float(code)/127)
            XCTAssertGreaterThan(gain,previous); previous = gain
        }
    }
    func testBassTuningChangesHeldNoteWithoutWaitingForNewTrigger() throws {
        let a=try XCTUnwrap(redbird_engine_create(48000,1024)),b=try XCTUnwrap(redbird_engine_create(48000,1024))
        defer { redbird_engine_destroy(a);redbird_engine_destroy(b) }
        var l=[Float](repeating:0,count:1024),r=l,baseline=l,other=r
        for e in [a,b] { redbird_engine_trigger_bass(e,0,36,1,false,false) }
        redbird_engine_render(a,1024,&l,&r);redbird_engine_render(b,1024,&baseline,&other)
        XCTAssertEqual(l,baseline)
        redbird_engine_set_parameter(a,0x1000,0.75)
        redbird_engine_render(a,1024,&l,&r);redbird_engine_render(b,1024,&baseline,&other)
        XCTAssertNotEqual(l,baseline)
    }
    func testAllEncodedPCFDataMatchesPinnedOriginalExtract() {
        for p in 0..<55 {
            XCTAssertEqual(redbird_pcf_period(Int32(p)),OriginalPCFPatterns.periods[p])
            XCTAssertEqual(redbird_pcf_grid(Int32(p)),OriginalPCFPatterns.grids[p])
            let cells=(0..<32).map { redbird_pcf_cell(Int32(p),Int32($0)) }
            XCTAssertEqual(cells,Array(OriginalPCFPatterns.cells[p*32..<(p+1)*32]))
        }
        XCTAssertEqual(redbird_pcf_period(-1),0)
        XCTAssertEqual(redbird_pcf_grid(55),0)
        XCTAssertEqual(redbird_pcf_cell(0,-1),0)
    }
    func testArbitraryRenderPartitionsDoNotSkipSamples() throws {
        func run(_ chunks:[Int]) throws -> [Float] {
            let e=try XCTUnwrap(redbird_engine_create(48000,1024))
            defer { redbird_engine_destroy(e) }
            redbird_engine_set_parameter(e,0x5002,1)
            redbird_engine_set_parameter(e,0x100c,1)
            redbird_engine_trigger_bass(e,0,36,1,true,false)
            var out=[Float](), offset=0
            while out.count<4096 {
                let n=min(chunks[offset % chunks.count],4096-out.count)
                var l=[Float](repeating:0,count:n),r=l
                redbird_engine_render(e,Int32(n),&l,&r)
                out+=l;offset+=1
            }
            return out
        }
        XCTAssertEqual(try run([64]),try run([1,7,63,65,129,511]))
    }
    func testUnitTrimIsIndependentRampedAndPersistsAcrossReset() throws {
        let a = try XCTUnwrap(redbird_engine_create(48000, 4096))
        let b = try XCTUnwrap(redbird_engine_create(48000, 4096))
        defer { redbird_engine_destroy(a); redbird_engine_destroy(b) }
        let sample = [Float](repeating: 0.02, count: 16000)
        for e in [a, b] {
            redbird_engine_load_sample(e, 1000, sample, Int32(sample.count), 48000)
            redbird_engine_trigger_drum(e, 2, 1, 1, 0.5, 1, 1, false, 0.5)
        }
        redbird_engine_set_parameter(b, 0x7002, 6)
        XCTAssertEqual(redbird_engine_get_parameter(b, 0x301b), redbird_engine_get_parameter(a, 0x301b))
        var neutral = [Float](repeating: 0, count: 4096), trimmed = neutral, right = neutral
        redbird_engine_render(a, 4096, &neutral, &right)
        redbird_engine_render(b, 4096, &trimmed, &right)
        let onset = Int(redbird_engine_latency_frames(a))
        XCTAssertEqual(trimmed[onset] / neutral[onset], 1, accuracy: 0.01)
        XCTAssertEqual(trimmed[3000] / neutral[3000], pow(10, 6.0 / 20), accuracy: 0.001)
        redbird_engine_reset(b)
        XCTAssertEqual(redbird_engine_get_parameter(b, 0x7002), 6)
        redbird_engine_set_parameter(b, 0x7002, 100)
        XCTAssertEqual(redbird_engine_get_parameter(b, 0x7002), 12)
    }
    func testProductionOutputHasOneDBStereoHeadroom() throws {
        let e=try XCTUnwrap(redbird_engine_create(44100,1024))
        defer { redbird_engine_destroy(e) }
        let sample=[Float](repeating:10,count:4096)
        redbird_engine_load_sample(e,1000,sample,4096,44100)
        redbird_engine_set_parameter(e,0x7002,12)
        redbird_engine_set_parameter(e,0x5000,1)
        redbird_engine_set_parameter(e,0x301b,1)
        redbird_engine_trigger_drum(e,2,1,1,0.5,1,1,false,0.5)
        var l=[Float](repeating:0,count:1024),r=l
        redbird_engine_render(e,1024,&l,&r)
        XCTAssertGreaterThan(l.map(abs).max() ?? 0,0.1)
        XCTAssertTrue((l+r).allSatisfy { $0.isFinite })
        XCTAssertLessThanOrEqual((l+r).map(abs).max() ?? 0,0.8912509)
    }
    func testEngineLifecycleAndParameters() {
        let engine = redbird_engine_create(44100.0, 512)
        XCTAssertNotNil(engine)
        defer { redbird_engine_destroy(engine) }

        // Test parameter setting and getting
        redbird_engine_set_parameter(engine, 0x1000, 0.75) // s1Tune
        XCTAssertEqual(redbird_engine_get_parameter(engine, 0x1000), 0.75, accuracy: 0.001)

        redbird_engine_set_parameter(engine, 0x1001, 0.35) // s1Cutoff
        XCTAssertEqual(redbird_engine_get_parameter(engine, 0x1001), 0.35, accuracy: 0.001)

        redbird_engine_set_parameter(engine, 0x5000, 0.90) // fxMasterVolume
        XCTAssertEqual(redbird_engine_get_parameter(engine, 0x5000), 0.90, accuracy: 0.001)

        redbird_engine_set_parameter(engine, 0x6000, 135.0) // Tempo
        XCTAssertEqual(redbird_engine_get_parameter(engine, 0x6000), 135.0, accuracy: 0.001)
    }

    func testTB303RenderingAndFiniteness() {
        let engine = redbird_engine_create(44100.0, 512)
        XCTAssertNotNil(engine)
        defer { redbird_engine_destroy(engine) }

        // Setup 303: Saw wave, resonant filter, accent
        redbird_engine_set_parameter(engine, 0x1000, 0.5) // Tune
        redbird_engine_set_parameter(engine, 0x1001, 0.7) // Cutoff
        redbird_engine_set_parameter(engine, 0x1002, 0.8) // Resonance
        redbird_engine_set_parameter(engine, 0x1005, 0.9) // Accent
        redbird_engine_set_parameter(engine, 0x1006, 0.0) // Saw

        // Trigger note 36 (C2) with accent
        redbird_engine_trigger_bass(engine, 0, 36, 1.0, true, false)

        var left = [Float](repeating: 0, count: 512)
        var right = [Float](repeating: 0, count: 512)

        redbird_engine_render(engine, 512, &left, &right)

        // Verify audio is non-silent and strictly finite
        var hasSignal = false
        for i in 0..<512 {
            XCTAssertTrue(left[i].isFinite, "Left sample \(i) is not finite: \(left[i])")
            XCTAssertTrue(right[i].isFinite, "Right sample \(i) is not finite: \(right[i])")
            XCTAssertLessThanOrEqual(abs(left[i]), 1.05, "Left sample \(i) exceeds bounds: \(left[i])")
            XCTAssertLessThanOrEqual(abs(right[i]), 1.05, "Right sample \(i) exceeds bounds: \(right[i])")
            if abs(left[i]) > 0.001 { hasSignal = true }
        }
        XCTAssertTrue(hasSignal, "Expected audible signal from TB-303")
    }

    func testDrumSamplePlaybackAndChoke() {
        let engine = redbird_engine_create(44100.0, 512)
        XCTAssertNotNil(engine)
        defer { redbird_engine_destroy(engine) }

        // Load synthetic pulse sample for ID 1000 (BD)
        var bdData = [Float](repeating: 0, count: 1024)
        for i in 0..<1024 {
            bdData[i] = sin(Float(i) * 0.1) * exp(-Float(i) / 200.0)
        }
        redbird_engine_load_sample(engine, 1000, bdData, 1024, 44100.0)

        // Trigger Bass Drum on TR-808 (unit 2, inst 1)
        redbird_engine_trigger_drum(engine, 2, 1, 1.0, 0.5, 0.5, 0.8, false, 0.5)

        var left = [Float](repeating: 0, count: 512)
        var right = [Float](repeating: 0, count: 512)
        redbird_engine_render(engine, 512, &left, &right)

        var maxSample: Float = 0
        for i in 0..<512 {
            XCTAssertTrue(left[i].isFinite)
            maxSample = max(maxSample, abs(left[i]))
        }
        XCTAssertGreaterThan(maxSample, 0.01, "Expected BD sample playback output")
    }

    func testOptimizedRenderBudget() throws {
        #if DEBUG
        throw XCTSkip("Timing budgets require an optimized Release build, without sanitizer overhead")
        #else
        let engine = redbird_engine_create(44100.0, 512)
        XCTAssertNotNil(engine)
        defer { redbird_engine_destroy(engine) }

        // Two synthesized bass voices; the loaded-sample stress mix is measured by FoundationProbe.
        redbird_engine_trigger_bass(engine, 0, 36, 1.0, true, true)
        redbird_engine_trigger_bass(engine, 1, 48, 1.0, false, false)
        redbird_engine_set_parameter(engine, 0x5002, 1.0) // PCF On
        redbird_engine_set_parameter(engine, 0x500e, 1.0) // Dist On
        redbird_engine_set_parameter(engine, 0x5009, 1.0) // Delay On

        var left = [Float](repeating: 0, count: 512)
        var right = [Float](repeating: 0, count: 512)

        let start = DispatchTime.now()
        let iterations = 1000 // 512,000 samples (~11.6 seconds of CD audio)
        for _ in 0..<iterations {
            redbird_engine_render(engine, 512, &left, &right)
        }
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000.0 // ms

        print("--> C++ Engine Rendered 11.6s of audio in \(elapsed) ms (Speedup: \(11600.0 / elapsed)x real-time)")
        XCTAssertLessThan(elapsed, 500.0, "Engine rendered too slowly: \(elapsed) ms for 11.6s of audio")
        #endif
    }
}
