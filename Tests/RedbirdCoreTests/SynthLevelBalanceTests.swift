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

}
