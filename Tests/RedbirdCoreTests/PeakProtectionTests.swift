import XCTest
import RedbirdNativeEngine

final class PeakProtectionTests: XCTestCase {
    private func render(rate: Double = 44100, strength: Float, amplitude: Float = 2, pan: Float = 0.5, blocks: [Int] = [4096]) throws -> ([Float], [Float]) {
        let engine = try XCTUnwrap(redbird_engine_create(rate, 512))
        defer { redbird_engine_destroy(engine) }
        redbird_engine_set_parameter(engine, 0x7020, strength)
        redbird_engine_reset(engine)
        redbird_engine_set_parameter(engine, 0x301c, pan)
        // Exercise a moderate overload with the original mixer curve. A much
        // larger signal hits the final ceiling at both half and zero protection.
        for id: UInt32 in [0x3008,0x301b,0x5000] { redbird_engine_set_parameter(engine,id,1) }
        let sample = (0..<Int(rate * 0.1)).map { Float(sin(2 * Double.pi * 440 * Double($0) / rate)) * amplitude }
        sample.withUnsafeBufferPointer { redbird_engine_load_sample(engine, 1000, $0.baseAddress, Int32($0.count), rate) }
        redbird_engine_trigger_drum(engine, 2, 1, 1, 0.5, 0.5, 0.5, false, 0.5)
        var l = [Float](repeating: 0, count: Int(rate * 0.08)), r = l
        var offset = 0, block = 0
        l.withUnsafeMutableBufferPointer { lp in
            r.withUnsafeMutableBufferPointer { rp in
                while offset < lp.count {
                    let n = min(blocks[block % blocks.count], lp.count - offset)
                    redbird_engine_render(engine, Int32(n), lp.baseAddress! + offset, rp.baseAddress! + offset)
                    offset += n; block += 1
                }
            }
        }
        return (l, r)
    }
    func testFullProtectionAppliesToTheFirstSampleAfterPreparation() throws {
        let e=try XCTUnwrap(redbird_engine_create(48000,512));defer{redbird_engine_destroy(e)}
        redbird_engine_set_parameter(e,0x7020,1)
        redbird_engine_load_sample(e,1000,[Float(20),0],2,48000)
        redbird_engine_trigger_drum(e,2,1,1,0.5,1,1,false,0.5)
        var l=Float(0),r=Float(0);redbird_engine_render(e,1,&l,&r)
        XCTAssertGreaterThan(l,0);XCTAssertLessThan(l,0.65)
    }
    func testPeakProtectionHasNoAddedLatencyEvenAtFullStrength() throws {
        for rate in [22050.0, 44100, 48000, 96000, 192000] {
            let e = try XCTUnwrap(redbird_engine_create(rate, 512))
            defer { redbird_engine_destroy(e) }
            redbird_engine_set_parameter(e, 0x7020, 1)
            redbird_engine_load_sample(e, 1000, [Float(0.1), 0], 2, rate)
            redbird_engine_trigger_drum(e, 2, 1, 1, 0.5, 1, 1, false, 0.5)
            var l = [Float](repeating: 0, count: 512), r = l
            redbird_engine_render(e, 512, &l, &r)
            XCTAssertEqual(redbird_engine_latency_frames(e), 0)
            XCTAssertGreaterThan(abs(l[0]), 0, "Protection must process the triggering sample without buffering")
        }
    }

    func testProtectionIsIndependentOfCallbackPartitionAndLinksUnequalChannels() throws {
        let a = try render(strength: 1, pan: 0.25)
        let b = try render(strength: 1, pan: 0.25, blocks: [1, 7, 64, 129, 511])
        XCTAssertEqual(a.0, b.0); XCTAssertEqual(a.1, b.1)
        func inverseWaveshaper(_ value: Float) -> Double {
            var lo = -3.0, hi = 3.0
            for _ in 0..<35 {
                let x = (lo + hi) / 2
                let y = x * (27 + x*x) / (27 + 9*x*x)
                if y < Double(value) { lo = x } else { hi = x }
            }
            return (lo + hi) / 2
        }
        for frame in a.0.indices where abs(a.0[frame]) > 0.01 {
            XCTAssertEqual(inverseWaveshaper(a.0[frame]), inverseWaveshaper(a.1[frame]) * 2, accuracy: 0.00001,
                           "Linked gain must retain the input stereo image before the master waveshaper")
        }
    }

    func testAllThirteenBusesAreImmediateAndResetStopsAudio() throws {
        let e = try XCTUnwrap(redbird_engine_create(48000, 512))
        defer { redbird_engine_destroy(e) }
        let sample = [Float](repeating: 0.1, count: 2048)
        for id: Int32 in 1000...1045 { redbird_engine_load_sample(e, id, sample, Int32(sample.count), 48000) }
        let left = (0..<13).map { _ in UnsafeMutablePointer<Float>.allocate(capacity: 512) }
        let right = (0..<13).map { _ in UnsafeMutablePointer<Float>.allocate(capacity: 512) }
        defer { for p in left + right { p.deallocate() } }
        var lp = left.map { Optional($0) }, rp = right.map { Optional($0) }
        XCTAssertEqual(redbird_engine_latency_frames(e), 0)
        // Excite all sources. Known nonzero drum attacks must arrive at the
        // master and every drum stem in their triggering sample.
        for unit: Int32 in [0, 1] { redbird_engine_trigger_bass(e, unit, 60, 0.5, false, false) }
        for unit: Int32 in [2, 3] { for instrument: Int32 in 1...12 { redbird_engine_trigger_drum(e, unit, instrument, 1, 0.5, 1, 1, false, 0.5) } }
        redbird_engine_render_multibus(e, 512, &lp, &rp, 0)
        for bus in [0] + Array(3..<13) {
            XCTAssertGreaterThan(abs(left[bus][0]) + abs(right[bus][0]), 0, "Immediate attack on bus \(bus)")
        }
        for bus in 0..<13 {
            XCTAssertGreaterThan((0..<512).map { abs(left[bus][$0]) }.max() ?? 0, 0, "bus \(bus)")
        }
        redbird_engine_reset(e)
        redbird_engine_render_multibus(e, 512, &lp, &rp, 0)
        for bus in 0..<13 { XCTAssertTrue((0..<512).allSatisfy { left[bus][$0] == 0 && right[bus][$0] == 0 }) }
        redbird_engine_trigger_drum(e, 2, 1, 1, 0.5, 1, 1, false, 0.5)
        redbird_engine_render_multibus(e, 32, &lp, &rp, 0)
        redbird_engine_all_notes_off(e)
        redbird_engine_render_multibus(e, 512, &lp, &rp, 0)
        for bus in 0..<13 { XCTAssertTrue((0..<512).allSatisfy { left[bus][$0] == 0 && right[bus][$0] == 0 }) }
    }

    func testGlobalSynthSlopesAndResonanceChangeSoundOnBothTracks() throws {
        func sound(mode: Int, unit: Int, slope: Float, resonance: Float) throws -> [Float] {
            let e = try XCTUnwrap(redbird_engine_create(44100, 512))
            defer { redbird_engine_destroy(e) }
            redbird_engine_set_parameter(e, 0x7020, 0)
            redbird_engine_set_parameter(e, UInt32(unit == 0 ? 0x7100 : 0x7200), Float(mode))
            redbird_engine_set_parameter(e, 0x7030 + UInt32(mode), slope)
            redbird_engine_set_parameter(e, 0x7040 + UInt32(mode), resonance)
            let base: UInt32 = unit == 0 ? 0x1000 : 0x2000
            for (offset, value): (UInt32, Float) in [(0, 0.5), (1, 0.4), (2, 0.8), (3, 0.2), (4, 0.7), (5, 0.7)] {
                redbird_engine_set_parameter(e, base + offset, value)
            }
            redbird_engine_trigger_bass(e, Int32(unit), 72, 0.5, false, false)
            var l = [Float](repeating: 0, count: 22050), r = l
            redbird_engine_render(e, Int32(l.count), &l, &r)
            XCTAssertTrue(l.allSatisfy(\.isFinite))
            return l
        }
        for mode in 0..<6 {
            for unit in 0..<2 {
                let baseline = try sound(mode: mode, unit: unit, slope: 24, resonance: 1)
                let shallow = try sound(mode: mode, unit: unit, slope: 12, resonance: 1)
                let damped = try sound(mode: mode, unit: unit, slope: 24, resonance: 0)
                if mode == 0 {
                    XCTAssertEqual(baseline, shallow, "OpenRB uses a fixed filter topology")
                } else {
                    XCTAssertGreaterThan(zip(baseline, shallow).map { abs($0 - $1) }.max() ?? 0, 0.001, "Slope mode \(mode) unit \(unit)")
                }
                XCTAssertGreaterThan(zip(baseline, damped).map { abs($0 - $1) }.max() ?? 0, 0.001, "Resonance mode \(mode) unit \(unit)")
            }
        }
    }

    func testNativeOutputStartsImmediatelyAtAllStrengths() throws {
        for rate in [44100.0, 48000, 96000, 192000] {
            for strength: Float in [0, 0.5, 1] {
                let (l, _) = try render(rate: rate, strength: strength, amplitude: 0.1)
                XCTAssertEqual(l[0], 0) // Source sine starts at zero.
                XCTAssertGreaterThan(abs(l[1]), 0, "The next source sample must arrive immediately")
            }
        }
    }
    func testProtectionStrengthReducesOverloadWithoutChangingLowLevelSound() throws {
        func peak(_ x: [Float]) -> Float { x.map(abs).max() ?? 0 }
        let dry = try render(strength: 0).0, middle = try render(strength: 0.5).0, full = try render(strength: 1).0
        XCTAssertLessThan(peak(full), 0.65)
        XCTAssertGreaterThan(peak(middle), peak(full) + 0.02)
        XCTAssertLessThan(peak(middle), peak(dry) - 0.02)
        let lowDry = try render(strength: 0, amplitude: 0.01).0
        let lowFull = try render(strength: 1, amplitude: 0.01).0
        XCTAssertEqual(lowDry, lowFull)
    }
}
