import XCTest
import RedbirdNativeEngine

final class BassFilterBehaviorTests: XCTestCase {
    private func render(cutoff: Float, envMod: Float, sampleRate: Double = 48000, unit: Int32 = 0) throws -> [Float] {
        let e = try XCTUnwrap(redbird_engine_create(sampleRate, 512))
        defer { redbird_engine_destroy(e) }
        let base: UInt32 = unit == 0 ? 0x1000 : 0x2000
        redbird_engine_set_parameter(e, base + 1, cutoff)
        redbird_engine_set_parameter(e, base + 2, 0)
        redbird_engine_set_parameter(e, base + 3, envMod)
        redbird_engine_set_parameter(e, base + 4, 0.5)
        redbird_engine_trigger_bass(e, unit, 60, 1, false, false)
        var l = [Float](repeating: 0, count: Int(sampleRate * 0.25)), r = l
        for offset in stride(from: 0, to: l.count, by: 500) {
            let count = min(500, l.count - offset)
            l.withUnsafeMutableBufferPointer { left in
                r.withUnsafeMutableBufferPointer { right in
                    redbird_engine_render(e, Int32(count), left.baseAddress! + offset, right.baseAddress! + offset)
                }
            }
        }
        return l
    }
    private func rms(_ signal: ArraySlice<Float>) -> Double {
        sqrt(signal.reduce(0) { $0 + Double($1) * Double($1) } / Double(signal.count))
    }
    func testClosedFilterStaysEffectiveWithMaximumEnvelopeDepthOnBoth303s() throws {
        for unit in [Int32(0), 1] {
            let closed = try render(cutoff: 0, envMod: 1, unit: unit)
            let open = try render(cutoff: 1, envMod: 1, unit: unit)
            // Allow the onset sweep; compare the audible decay at 150–250 ms.
            XCTAssertLessThan(rms(closed[7200...]) / rms(open[7200...]), 0.5,
                              "ENV.MOD must not override the closed Cutoff throughout the note")
        }
    }
    func testCutoffSweepIsMonotonicAcrossSampleRatesAndEnvelopeSettings() throws {
        for rate in [44100.0, 48000, 96000] {
            for env: Float in [0, 0.5, 1] {
                let closed = try render(cutoff: 0, envMod: env, sampleRate: rate)
                let mid = try render(cutoff: 0.5, envMod: env, sampleRate: rate)
                let open = try render(cutoff: 1, envMod: env, sampleRate: rate)
                let start = Int(rate * 0.15)
                XCTAssertLessThan(rms(closed[start...]), rms(mid[start...]))
                XCTAssertLessThan(rms(mid[start...]), rms(open[start...]))
                XCTAssertTrue((closed + mid + open).allSatisfy { $0.isFinite && abs($0) <= 0.8912509 })
            }
        }
    }
    func testHeldNoteCutoffEditTakesEffectInTheNextOpenRBBlock() throws {
        for unit: Int32 in [0, 1] {
            let edited = try XCTUnwrap(redbird_engine_create(44100, 512))
            let baseline = try XCTUnwrap(redbird_engine_create(44100, 512))
            defer { redbird_engine_destroy(edited); redbird_engine_destroy(baseline) }
            func render(_ engine: OpaquePointer, _ frames: Int) -> [Float] {
                var left = [Float](repeating: 0, count: frames), right = left
                redbird_engine_render(engine, Int32(frames), &left, &right)
                return left
            }
            for engine in [edited, baseline] {
                redbird_engine_trigger_bass(engine, unit, 60, 1, false, false)
            }
            // Change the cutoff 17 samples into the third OpenRB block.
            XCTAssertEqual(render(edited, 145), render(baseline, 145))
            redbird_engine_set_parameter(edited, unit == 0 ? 0x1001 : 0x2001, 0)
            XCTAssertEqual(render(edited, 47), render(baseline, 47))
            XCTAssertNotEqual(render(edited, 64), render(baseline, 64))
        }
    }

}
