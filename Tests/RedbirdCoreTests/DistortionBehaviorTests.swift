import XCTest
import RedbirdNativeEngine
@testable import RedbirdCore

final class DistortionBehaviorTests: XCTestCase {
    private func render(rate: Double = 48000, frequency: Double = 1000,
                        amount: Float, enabled: Bool = true, routed: Bool = true) throws -> [Float] {
        let engine = try XCTUnwrap(redbird_engine_create(rate, 256))
        defer { redbird_engine_destroy(engine) }
        let samples = (0..<Int(rate / 4)).map { Float(sin(2 * Double.pi * frequency * Double($0) / rate)) * 0.4 }
        redbird_engine_load_sample(engine, 1000, samples, Int32(samples.count), rate)
        redbird_engine_set_parameter(engine, 0x500e, enabled ? 1 : 0)
        redbird_engine_set_parameter(engine, 0x500f, amount)
        redbird_engine_set_parameter(engine, 0x5010, 0)
        redbird_engine_set_parameter(engine, 0x301f, routed ? 1 : 0)
        redbird_engine_trigger_drum(engine, 2, 1, 1, 0.5, 1, 1, false, 0.5)
        var left = [Float](repeating: 0, count: 8192), right = left
        redbird_engine_render(engine, 8192, &left, &right)
        XCTAssertEqual(left, right)
        XCTAssertTrue(left.allSatisfy(\.isFinite))
        return left
    }
    private func rms(_ signal: [Float]) -> Double {
        sqrt(signal[1024..<4096].reduce(0.0) { $0 + Double($1) * Double($1) } / 3072)
    }
    func testZeroAmountAndUnassignedRouteRemainExactDryBypasses() throws {
        let dry = try render(amount: 1, enabled: false)
        XCTAssertEqual(try render(amount: 0), dry)
        XCTAssertEqual(try render(amount: 1, routed: false), dry)
    }
    func testTinyAmountEntersContinuouslyFromDry() throws {
        let dry = try render(frequency: 12000, amount: 0, enabled: false)
        let wet = try render(frequency: 12000, amount: 0.001)
        let difference = zip(dry, wet).map { abs($0 - $1) }.max()!
        XCTAssertLessThan(difference, 0.002 * dry.map(abs).max()!)
    }
    func testWarmthAttenuatesHighFrequenciesAtEverySampleRate() throws {
        for rate in [44100.0, 48000, 96000] {
            let lowGain = try rms(render(rate: rate, amount: 1)) / rms(render(rate: rate, amount: 1, enabled: false))
            let highGain = try rms(render(rate: rate, frequency: 12000, amount: 1)) / rms(render(rate: rate, frequency: 12000, amount: 1, enabled: false))
            XCTAssertLessThan(highGain / lowGain, 0.7, "rate \(rate): warmth must roll off the upper band")
            XCTAssertGreaterThan(lowGain, 0.1, "Distortion must retain an audible fundamental")
        }
    }
    func testAllBackendsAndAllUnitsKeepDryBypassAndBlockIndependentWetAudio() throws {
        let samples = try RenderKernelTests.samples()
        let routes: [ParameterID] = [.s1DistOn, .s2DistOn, .d8DistOn, .d9DistOn]
        for backend in [SoundEngineBackend.legacy, .nativeReference, .cxxDirect] {
            for unit in UnitID.allCases {
                func output(amount: Float, enabled: Bool, block: Int, resendRoute: Bool = false) throws -> [Float] {
                    let kernel = RenderKernel(backend: backend)
                    try kernel.prepare(configuration: .init(sampleRate: 48000, maxFrames: 1024), samples: samples)
                    for (id, value): (ParameterID, Float) in [(.fxDistOn, enabled ? 1 : 0),
                        (.fxDistAmount, amount), (.fxDistShape, 0.5), (.fxPcfOn, 0), (.fxDelayOn, 0),
                        (.fxCompOn, 0), (routes[Int(unit.rawValue)], 1)] {
                        XCTAssertTrue(kernel.mailbox.trySubmit(.init(kind: 1, parameter: id.rawValue, value: value)))
                    }
                    // The reference adapter intentionally ramps continuous controls
                    // for 5 ms. Settle them on silence before comparing exact dry audio.
                    var warmL = [Float](repeating: 0, count: 512), warmR = warmL
                    kernel.render(frameCount: 512, left: &warmL, right: &warmR)
                    var rack = RackPatternSnapshot(), pattern = FixedPattern()
                    if unit.rawValue < 2 { pattern.setStep(0, midiNote: 48, accent: true, slide: false, rest: false) }
                    else { pattern.setHit(instrument: 1, step: 0, value: 2) }
                    rack.setPattern(pattern, unit: unit, id: PatternID(bank: 0, slot: 0)!)
                    _ = kernel.mailbox.publishPatternSnapshot(rack)
                    _ = kernel.mailbox.trySubmit(.play(generation: kernel.mailbox.transportGeneration))
                    var result: [Float] = [], left = [Float](repeating: 0, count: block), right = left
                    for index in 0..<(4096 / block) {
                        if resendRoute && index > 0 {
                            for id in [ParameterID.fxDistOn, routes[Int(unit.rawValue)]] {
                                _ = kernel.mailbox.trySubmit(.init(kind: 1, parameter: id.rawValue, value: 1))
                            }
                        }
                        kernel.render(frameCount: block, left: &left, right: &right)
                        result += left
                    }
                    XCTAssertTrue(result.allSatisfy(\.isFinite))
                    return result
                }
                let dry = try output(amount: 1, enabled: false, block: 1024)
                XCTAssertTrue(try output(amount: 0, enabled: true, block: 1024) == dry, "\(backend), \(unit)")
                let wet = try output(amount: 0.8, enabled: true, block: 1024)
                XCTAssertNotEqual(wet, dry, "Distortion must reach \(backend), \(unit)")
                XCTAssertTrue(try output(amount: 0.8, enabled: true, block: 64) == wet, "Block partition: \(backend), \(unit)")
                XCTAssertTrue(try output(amount: 0.8, enabled: true, block: 64, resendRoute: true) == wet,
                              "Identical routing events must preserve filter history: \(backend), \(unit)")
            }
        }
    }

}
