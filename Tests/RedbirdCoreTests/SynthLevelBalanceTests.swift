import XCTest
import RedbirdNativeEngine

final class SynthLevelBalanceTests: XCTestCase {
    private func level(mode: Int, note: UInt8, rate: Double) throws -> Double {
        let e = try XCTUnwrap(redbird_engine_create(rate, 512))
        defer { redbird_engine_destroy(e) }
        redbird_engine_set_parameter(e, 0x7100, Float(mode))
        redbird_engine_trigger_bass(e, 0, note, 1, false, false)
        var left = [Float](repeating: 0, count: 512), right = left
        let total = Int(rate * 0.25), skip = Int(rate * 0.01)
        var energy = 0.0, count = 0
        for offset in stride(from: 0, to: total, by: 512) {
            let frames = min(512, total - offset)
            redbird_engine_render(e, Int32(frames), &left, &right)
            for i in 0..<frames where offset + i >= skip {
                energy += (Double(left[i]) * Double(left[i]) + Double(right[i]) * Double(right[i])) * 0.5
                count += 1
            }
        }
        return sqrt(energy / Double(count))
    }
    func testDefaultEngineLevelsStayWithinThreeDBOf303AcrossBassNotesAndRates() throws {
        for rate in [44100.0, 48000, 96000] {
            for note: UInt8 in [36, 43, 48, 55, 60] {
                let reference = try level(mode: 0, note: note, rate: rate)
                for mode in 1...5 {
                    let ratio = try level(mode: mode, note: note, rate: rate) / reference
                    let differenceDB = 20 * log10(ratio)
                    XCTAssertGreaterThanOrEqual(differenceDB, -3, "Engine \(mode), note \(note), \(rate) Hz")
                    XCTAssertLessThanOrEqual(differenceDB, 3, "Engine \(mode), note \(note), \(rate) Hz")
                }
            }
        }
    }
    func testBoostedEnginesRemainBoundedInALoudFullRack() throws {
        for mode in 1...5 {
            let e = try XCTUnwrap(redbird_engine_create(48000, 1024))
            defer { redbird_engine_destroy(e) }
            redbird_engine_set_parameter(e, 0x5000, 1)
            for unit: UInt32 in [0, 1] {
                let controls: UInt32 = unit == 0 ? 0x1000 : 0x2000
                let extras: UInt32 = unit == 0 ? 0x7100 : 0x7200
                redbird_engine_set_parameter(e, extras, Float(mode))
                redbird_engine_set_parameter(e, extras + 1, 0)
                redbird_engine_set_parameter(e, extras + 3, 1)
                redbird_engine_set_parameter(e, extras + 5, 1)
                redbird_engine_set_parameter(e, controls + 1, 1)
                redbird_engine_set_parameter(e, controls + 2, 0)
                redbird_engine_set_parameter(e, controls + 5, 1)
                redbird_engine_set_parameter(e, controls + 7, 1)
                redbird_engine_set_parameter(e, 0x7000 + unit, 12)
                redbird_engine_trigger_bass(e, Int32(unit), UInt8(48 + unit * 7), 1, true, false)
            }
            let loudSample = [Float](repeating: 2, count: 8192)
            for sampleID: Int32 in [1000, 1025] {
                redbird_engine_load_sample(e, sampleID, loudSample, Int32(loudSample.count), 48000)
            }
            for unit: Int32 in [2, 3] {
                redbird_engine_set_parameter(e, 0x7000 + UInt32(unit), 12)
                redbird_engine_trigger_drum(e, unit, 1, 1, 0.5, 1, 1, false, 0.5)
            }
            var l = [Float](repeating: 0, count: 1024), r = l
            var peak: Float = 0
            for _ in 0..<24 {
                redbird_engine_render(e, 1024, &l, &r)
                for sample in l + r {
                    XCTAssertTrue(sample.isFinite)
                    XCTAssertLessThanOrEqual(abs(sample), 0.8912509)
                    peak = max(peak, abs(sample))
                }
            }
            XCTAssertGreaterThan(peak, 0.2, "The headroom fixture must exercise a loud mix")
        }
    }

    func testPerEngineVolumeTrimsIndependentlyScaleEachSynthEngine() throws {
        let rate = 48000.0
        for mode in 0...5 {
            func renderWithTrim(_ db: Float, targetMode: Int) throws -> Double {
                let e = try XCTUnwrap(redbird_engine_create(rate, 512))
                defer { redbird_engine_destroy(e) }
                redbird_engine_set_parameter(e, 0x7100, Float(mode))
                redbird_engine_set_parameter(e, UInt32(0x7010 + targetMode), db)
                // Warm up 50ms in silence so trim smoothing settles
                var left = [Float](repeating: 0, count: 512), right = left
                for _ in 0..<6 {
                    redbird_engine_render(e, 512, &left, &right)
                }
                redbird_engine_trigger_bass(e, 0, 48, 1, false, false)
                var energy = 0.0, count = 0
                for _ in 0..<16 {
                    redbird_engine_render(e, 512, &left, &right)
                    for i in 0..<512 {
                        energy += (Double(left[i]) * Double(left[i]) + Double(right[i]) * Double(right[i])) * 0.5
                        count += 1
                    }
                }
                return sqrt(energy / Double(count))
            }
            let minus6 = try renderWithTrim(-6, targetMode: mode)
            let zero = try renderWithTrim(0, targetMode: mode)
            let plus6 = try renderWithTrim(6, targetMode: mode)
            let otherMode = (mode + 1) % 6
            let otherTrimmed = try renderWithTrim(-12, targetMode: otherMode)

            let diffDown = 20 * log10(zero / minus6)
            let diffUp = 20 * log10(plus6 / zero)
            XCTAssertEqual(Float(redbird_engine_get_parameter(try XCTUnwrap(redbird_engine_create(rate, 64)), UInt32(0x7010 + mode))), 0, accuracy: 0.001)
            XCTAssertGreaterThan(diffDown, 5.5, "Engine \(mode) -6 dB trim must attenuate by ~6 dB")
            XCTAssertLessThan(diffDown, 6.5, "Engine \(mode) -6 dB trim must attenuate by ~6 dB")
            XCTAssertGreaterThan(diffUp, 4.5, "Engine \(mode) +6 dB trim must boost level")
            XCTAssertEqual(otherTrimmed, zero, accuracy: 1e-6, "Trimming engine \(otherMode) must not affect engine \(mode)")
        }
    }

    func testModernSynthFilterEnvelopeAndControlsRespondAcrossAllEngines() throws {
        let rate = 48000.0
        for mode in 1...5 {
            func renderStats(configure: (OpaquePointer) -> Void) throws -> (rms: Double, hfRms: Double, lateRms: Double, sideRms: Double) {
                let e = try XCTUnwrap(redbird_engine_create(rate, 512))
                defer { redbird_engine_destroy(e) }
                // Isolate timbre at unity fader; do not depend on the replaced linear law.
                redbird_engine_set_parameter(e, 0x1007, 1)
                redbird_engine_set_parameter(e, 0x7100, Float(mode))
                configure(e)
                redbird_engine_trigger_bass(e, 0, 48, 1, false, false)
                var left = [Float](repeating: 0, count: 512), right = left
                var energy = 0.0, hfEnergy = 0.0, lateEnergy = 0.0, sideEnergy = 0.0
                var count = 0, lateCount = 0
                var prevL = 0.0
                for block in 0..<24 {
                    redbird_engine_render(e, 512, &left, &right)
                    for i in 0..<512 {
                        let l = Double(left[i]), r = Double(right[i])
                        let m = 0.5 * (l + r), s = 0.5 * (l - r)
                        let d = l - prevL
                        prevL = l
                        energy += 0.5 * (l * l + r * r)
                        hfEnergy += d * d
                        sideEnergy += s * s
                        count += 1
                        if block >= 12 {
                            lateEnergy += m * m + s * s
                            lateCount += 1
                        }
                    }
                }
                return (
                    sqrt(energy / Double(count)),
                    sqrt(hfEnergy / Double(count)),
                    sqrt(lateEnergy / Double(lateCount)),
                    sqrt(sideEnergy / Double(count))
                )
            }

            // 1. Cutoff: low vs high must strongly change high-frequency energy
            let lowCut = try renderStats { e in
                redbird_engine_set_parameter(e, 0x1001, 0.12)
                redbird_engine_set_parameter(e, 0x1003, 0.0)
            }
            let highCut = try renderStats { e in
                redbird_engine_set_parameter(e, 0x1001, 0.88)
                redbird_engine_set_parameter(e, 0x1003, 0.0)
            }
            XCTAssertGreaterThan(highCut.hfRms, lowCut.hfRms * 2.5, "Cutoff must strongly brighten engine \(mode)")

            // 2. Env Mod: 0 vs 1 at low base cutoff must strongly increase brightness
            let envOff = try renderStats { e in
                redbird_engine_set_parameter(e, 0x1001, 0.15)
                redbird_engine_set_parameter(e, 0x1003, 0.0)
            }
            let envOn = try renderStats { e in
                redbird_engine_set_parameter(e, 0x1001, 0.15)
                redbird_engine_set_parameter(e, 0x1003, 1.0)
            }
            XCTAssertGreaterThan(envOn.hfRms, envOff.hfRms * 1.8, "Env Mod must open the filter on engine \(mode)")

            // 3. Sustain + Decay: low sustain with short decay must decay much lower than high sustain
            let lowSus = try renderStats { e in
                redbird_engine_set_parameter(e, 0x1004, 0.1)
                redbird_engine_set_parameter(e, 0x7103, 0.05)
            }
            let highSus = try renderStats { e in
                redbird_engine_set_parameter(e, 0x1004, 0.1)
                redbird_engine_set_parameter(e, 0x7103, 0.95)
            }
            XCTAssertGreaterThan(highSus.lateRms, lowSus.lateRms * 4.0, "Sustain + short Decay must shape held level on engine \(mode)")

            // 4. Voice Level (0x1005): 0 is silent, 1 is much louder than 0.15
            let silentVoice = try renderStats { e in redbird_engine_set_parameter(e, 0x1005, 0.0) }
            let quietVoice = try renderStats { e in redbird_engine_set_parameter(e, 0x1005, 0.15) }
            let loudVoice = try renderStats { e in redbird_engine_set_parameter(e, 0x1005, 1.0) }
            XCTAssertLessThan(silentVoice.rms, 1e-6, "Voice Level 0 must silence engine \(mode)")
            XCTAssertGreaterThan(loudVoice.rms, quietVoice.rms * 5.0, "Voice Level must have wide dynamic range on engine \(mode)")

            // 5. Stereo controls on stereo-capable engines (Juno Chorus=2, Supersaw=3)
            if mode == 2 || mode == 3 {
                let mono = try renderStats { e in
                    redbird_engine_set_parameter(e, 0x7105, 0.0)
                    redbird_engine_set_parameter(e, 0x7106, 0.0)
                }
                let wide = try renderStats { e in
                    redbird_engine_set_parameter(e, 0x7105, 1.0)
                    redbird_engine_set_parameter(e, 0x7106, 1.0)
                }
                XCTAssertGreaterThan(wide.sideRms, mono.sideRms + 0.005, "Stereo spread/chorus must widen engine \(mode)")
            }

            // 6. Engine-specific SHAPE (0x7104), SPREAD (0x7105), MOTION (0x7106) controls must audibly change the signal
            for extraParam: UInt32 in [0x7104, 0x7105, 0x7106] {
                let eLow = try XCTUnwrap(redbird_engine_create(rate, 512))
                let eHigh = try XCTUnwrap(redbird_engine_create(rate, 512))
                defer { redbird_engine_destroy(eLow); redbird_engine_destroy(eHigh) }
                for e in [eLow, eHigh] {
                    redbird_engine_set_parameter(e, 0x1007, 1)
                    redbird_engine_set_parameter(e, 0x7100, Float(mode))
                    redbird_engine_set_parameter(e, 0x1001, 0.8)
                    if mode == 5 && extraParam == 0x7106 {
                        redbird_engine_set_parameter(e, 0x7104, 0.25)
                    }
                }
                redbird_engine_set_parameter(eLow, extraParam, 0.0)
                redbird_engine_set_parameter(eHigh, extraParam, 1.0)
                redbird_engine_trigger_bass(eLow, 0, 48, 1, false, false)
                redbird_engine_trigger_bass(eHigh, 0, 48, 1, false, false)
                var l0 = [Float](repeating: 0, count: 512), r0 = l0
                var l1 = [Float](repeating: 0, count: 512), r1 = l1
                var diffEnergy = 0.0
                for _ in 0..<12 {
                    redbird_engine_render(eLow, 512, &l0, &r0)
                    redbird_engine_render(eHigh, 512, &l1, &r1)
                    for i in 0..<512 {
                        let dl = Double(l1[i] - l0[i])
                        let dr = Double(r1[i] - r0[i])
                        diffEnergy += 0.5 * (dl * dl + dr * dr)
                    }
                }
                let diffRms = sqrt(diffEnergy / Double(12 * 512))
                XCTAssertGreaterThan(diffRms, 0.005, "Extra parameter \(String(format: "0x%04x", extraParam)) must audibly affect engine \(mode)")
            }
        }
    }

    func testFirstOfflineBlockUsesRestoredTrimWithoutRamp() throws {
        func render(trim: Float) throws -> [Float] {
            let engine = try XCTUnwrap(redbird_engine_create(44_100, 64))
            defer { redbird_engine_destroy(engine) }
            redbird_engine_set_parameter(engine, 0x1007, 0.1)
            redbird_engine_set_parameter(engine, 0x7000, trim)
            redbird_engine_settle_offline_controls(engine)
            redbird_engine_trigger_bass(engine, 0, 48, 1, false, false)
            var left = [Float](repeating: 0, count: 64), right = left
            redbird_engine_render(engine, 64, &left, &right)
            return left
        }
        let neutral = try render(trim: 0)
        let attenuated = try render(trim: -12)
        XCTAssertGreaterThan(neutral.map(abs).max() ?? 0, 0.00001)
        let gain = Float(pow(10.0, -12.0 / 20))
        for (dry, trimmed) in zip(neutral, attenuated) {
            XCTAssertEqual(trimmed, dry * gain, accuracy: 0.000001)
        }
    }
}
