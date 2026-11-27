import XCTest
import RedbirdNativeEngine

final class OpenRB303Tests: XCTestCase {
    func testNative303ConsumesLegatoNotesOnOpenRBBlockBoundaries() throws {
        for unit: Int32 in [0, 1] {
            let voice = try XCTUnwrap(redbird_engine_create(44100, 128))
            let idle = try XCTUnwrap(redbird_engine_create(44100, 128))
            defer { redbird_engine_destroy(voice); redbird_engine_destroy(idle) }
            func render(_ engine: OpaquePointer, _ frames: Int) -> [Float] {
                var left = [Float](repeating: 0, count: frames), right = left
                redbird_engine_render(engine, Int32(frames), &left, &right)
                return left
            }

            for engine in [voice, idle] {
                redbird_engine_trigger_bass(engine, unit, 48, 1, false, false)
            }
            XCTAssertEqual(render(voice, 17), render(idle, 17))
            redbird_engine_trigger_bass(voice, unit, 60, 1, true, true)
            XCTAssertEqual(render(voice, 47), render(idle, 47))
            let block = render(voice, 64)
            XCTAssertTrue(block.allSatisfy(\.isFinite))
            XCTAssertGreaterThan(zip(block, render(idle, 64)).map { abs($0 - $1) }.max() ?? 0, 0.001)
        }
    }

    func testDownsamplingSuppressesFoldedSquareHarmonics() throws {
        func render(rate: Double) throws -> [Float] {
            let engine = try XCTUnwrap(redbird_engine_create(rate, 512))
            defer { redbird_engine_destroy(engine) }
            redbird_engine_set_parameter(engine, 0x1001, 1)
            redbird_engine_set_parameter(engine, 0x1002, 0)
            redbird_engine_set_parameter(engine, 0x1003, 0)
            redbird_engine_set_parameter(engine, 0x1006, 1)
            redbird_engine_trigger_bass(engine, 0, 83, 1, false, false)
            var output: [Float] = []
            var left = [Float](repeating: 0, count: 512), right = left
            for _ in 0..<Int(rate / 512) {
                redbird_engine_render(engine, 512, &left, &right)
                output += left
            }
            return output
        }

        func amplitude(_ samples: [Float], rate: Double, hz: Double) -> Double {
            let steady = Array(samples.suffix(Int(rate * 0.5)))
            var real = 0.0, imaginary = 0.0
            for (i, sample) in steady.enumerated() {
                let window = 0.5 - 0.5 * cos(2 * .pi * Double(i) / Double(steady.count))
                let phase = 2 * Double.pi * hz * Double(i) / rate
                real += Double(sample) * window * cos(phase)
                imaginary += Double(sample) * window * sin(phase)
            }
            return hypot(real, imaginary) * 4 / Double(steady.count)
        }

        let fundamental = 440 * pow(2, Double(83 - 69) / 12)
        let harmonic = 13 * fundamental
        let native = try render(rate: 44100)
        let lower = try render(rate: 22050)
        let reference = amplitude(native, rate: 44100, hz: harmonic)
        XCTAssertGreaterThan(reference, 0.000001)
        XCTAssertLessThan(amplitude(lower, rate: 22050, hz: 22050 - harmonic), reference * 0.45)
        XCTAssertEqual(amplitude(lower, rate: 22050, hz: fundamental),
                       amplitude(native, rate: 44100, hz: fundamental), accuracy: 0.0005)
    }
}
