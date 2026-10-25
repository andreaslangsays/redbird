import XCTest
import RedbirdNativeEngine

final class NativeEffectRoutingTests: XCTestCase {
    private func signal(power: Bool, masterRoute: Bool) throws -> [Float] {
        let e = try XCTUnwrap(redbird_engine_create(48000, 512))
        defer { redbird_engine_destroy(e) }
        let sample = [Float](repeating: 0.8, count: 8192)
        redbird_engine_load_sample(e, 1000, sample, Int32(sample.count), 48000)
        // Keep the compressor fixture above its threshold under the original Level curve.
        redbird_engine_set_parameter(e, 0x3008, 1)
        redbird_engine_set_parameter(e, 0x301b, 1)
        redbird_engine_set_parameter(e, 0x5000, 1)
        redbird_engine_set_parameter(e, 0x5011, power ? 1 : 0)
        redbird_engine_set_parameter(e, 0x5001, masterRoute ? 1 : 0)
        redbird_engine_set_parameter(e, 0x5012, 1)
        redbird_engine_set_parameter(e, 0x5013, 1)
        redbird_engine_trigger_drum(e, 2, 1, 1, 0.5, 1, 1, false, 0.5)
        var l = [Float](repeating: 0, count: 4096), r = l
        redbird_engine_render(e, 4096, &l, &r)
        return l
    }
    func testUnassignedCompressorAndPoweredOffMasterRouteAreTrueBypasses() throws {
        let dry = try signal(power: false, masterRoute: false)
        XCTAssertTrue(try signal(power: true, masterRoute: false) == dry)
        XCTAssertTrue(try signal(power: false, masterRoute: true) == dry)
        XCTAssertNotEqual(try signal(power: true, masterRoute: true), dry)
    }
    func testNativePCFCutoffStepAvoidsResonantImpulseAcrossSampleRates() throws {
        for rate in [44100.0, 48000, 96000] {
            let engine = try XCTUnwrap(redbird_engine_create(rate, 512))
            defer { redbird_engine_destroy(engine) }
            let frames = Int(rate * 0.6)
            let sample = (0..<frames).map { Float(sin(2 * Double.pi * 60 * Double($0) / rate)) * 0.1 }
            redbird_engine_load_sample(engine, 1000, sample, Int32(sample.count), rate)
            for (address, value): (UInt32, Float) in [(0x5002, 1), (0x3020, 1), (0x5005, 0), (0x5006, 1), (0x5007, 0), (0x301b, 1), (0x3010, 1), (0x5000, 1)] {
                redbird_engine_set_parameter(engine, address, value)
            }
            redbird_engine_trigger_drum(engine, 2, 1, 1, 0.5, 1, 0.5, false, 0.5)
            var previous: Float = 0, maximumJump: Float = 0, peak: Float = 0
            for frame in 0..<Int(rate * 0.55) {
                if frame == Int(rate * 0.4) { redbird_engine_set_parameter(engine, 0x5005, 1) }
                var left: Float = 0, right: Float = 0
                redbird_engine_process_sample(engine, &left, &right)
                peak = max(peak, abs(left))
                if frame >= Int(rate * 0.39) { maximumJump = max(maximumJump, abs(left - previous)) }
                previous = left
            }
            XCTAssertGreaterThan(peak, 0.01)
            XCTAssertLessThan(maximumJump, 0.12, "PCF cutoff control must slew before updating resonant coefficients at \(rate)")
        }
    }

    func testSharedPCFDoesNotDuplicateSeparateSynthOutputIntoMaster() throws {
        func render(separateSynthPlaying: Bool) throws -> ([Float], [Float]) {
            let engine = try XCTUnwrap(redbird_engine_create(48000, 512))
            defer { redbird_engine_destroy(engine) }
            for (address, value): (UInt32, Float) in [(0x5002, 1), (0x5005, 0.2), (0x100c, 1), (0x200c, 1)] {
                redbird_engine_set_parameter(engine, address, value)
            }
            if separateSynthPlaying { redbird_engine_trigger_bass(engine, 0, 36, 1, false, false) }
            redbird_engine_trigger_bass(engine, 1, 48, 1, false, false)
            let left = (0..<13).map { _ -> UnsafeMutablePointer<Float>? in
                let pointer = UnsafeMutablePointer<Float>.allocate(capacity: 512)
                pointer.initialize(repeating: 0, count: 512); return pointer
            }
            let right = (0..<13).map { _ -> UnsafeMutablePointer<Float>? in
                let pointer = UnsafeMutablePointer<Float>.allocate(capacity: 512)
                pointer.initialize(repeating: 0, count: 512); return pointer
            }
            defer { for pointer in left + right { pointer?.deinitialize(count: 512); pointer?.deallocate() } }
            left.withUnsafeBufferPointer { l in right.withUnsafeBufferPointer { r in
                redbird_engine_render_multibus(engine, 512, l.baseAddress, r.baseAddress, 1 << 1)
            } }
            return (Array(UnsafeBufferPointer(start: left[0], count: 512)), Array(UnsafeBufferPointer(start: left[1], count: 512)))
        }
        let baseline = try render(separateSynthPlaying: false)
        let separate = try render(separateSynthPlaying: true)
        XCTAssertGreaterThan(separate.1.map(abs).max() ?? 0, 0)
        XCTAssertGreaterThan(baseline.0.map(abs).max() ?? 0, 0)
        XCTAssertEqual(separate.0, baseline.0)
    }

    func testNativePCFFilterDrainsDuringLongMuteBeforeUnmute() throws {
        let engine = try XCTUnwrap(redbird_engine_create(48000, 512))
        defer { redbird_engine_destroy(engine) }
        for (id, value): (UInt32, Float) in [(0x5002, 1), (0x100c, 1), (0x5005, 0), (0x5006, 1), (0x5007, 0)] {
            redbird_engine_set_parameter(engine, id, value)
        }
        redbird_engine_trigger_bass(engine, 0, 36, 1, false, false)
        var left = [Float](repeating: 0, count: 512), right = left
        redbird_engine_render(engine, 512, &left, &right)
        redbird_engine_all_notes_off(engine)
        redbird_engine_set_parameter(engine, 0x100a, 0)
        for block in 0..<500 {
            redbird_engine_render(engine, 512, &left, &right)
            let delay = block == 0 ? Int(redbird_engine_latency_frames(engine)) : 0
            XCTAssertTrue(left.dropFirst(delay).allSatisfy { $0 == 0 })
        }
        redbird_engine_set_parameter(engine, 0x100a, 1)
        redbird_engine_render(engine, 512, &left, &right)
        XCTAssertLessThan(left.map(abs).max() ?? 0, 0.0000001,
                          "A PCF with no audible source must drain, rather than freeze and replay stored ringing")
    }

    func testLongDelayUsesMusicalTimeRatherThanFixedSampleCapacity() throws {
        for rate in [44100.0, 96000] {
            let e = try XCTUnwrap(redbird_engine_create(rate, 1024))
            defer { redbird_engine_destroy(e) }
            let sample: [Float] = [1, 0]
            redbird_engine_load_sample(e, 1000, sample, 2, rate)
            redbird_engine_set_parameter(e, 0x6000, 20)
            redbird_engine_set_parameter(e, 0x5009, 1)
            redbird_engine_set_parameter(e, 0x500a, 16)
            redbird_engine_set_parameter(e, 0x500c, 0)
            redbird_engine_set_parameter(e, 0x301d, 1)
            redbird_engine_trigger_drum(e, 2, 1, 1, 0.5, 1, 1, false, 0.5)
            let delay = Int(redbird_engine_latency_frames(e))
            let echoFrame = Int(rate * 12) + delay
            var firstEcho: Int?
            var l = [Float](repeating: 0, count: 1024), r = l
            for offset in stride(from: 0, through: echoFrame, by: 1024) {
                redbird_engine_render(e, 1024, &l, &r)
                for i in l.indices where offset + i > delay + 10 && abs(l[i]) > 0.001 {
                    if firstEcho == nil { firstEcho = offset + i }
                }
            }
            XCTAssertEqual(firstEcho, echoFrame)
        }
    }
    func testDelayBypassDiscardsPendingEchoWithoutClearingStorage() throws {
        let e = try XCTUnwrap(redbird_engine_create(48000, 1024))
        defer { redbird_engine_destroy(e) }
        let sample: [Float] = [1, 0]
        redbird_engine_load_sample(e, 1000, sample, 2, 48000)
        redbird_engine_set_parameter(e, 0x6000, 120)
        redbird_engine_set_parameter(e, 0x5009, 1)
        redbird_engine_set_parameter(e, 0x500a, 1)
        redbird_engine_set_parameter(e, 0x500c, 0.8)
        redbird_engine_set_parameter(e, 0x301d, 1)
        redbird_engine_trigger_drum(e, 2, 1, 1, 0.5, 1, 1, false, 0.5)
        var l = [Float](repeating: 0, count: 1024), r = l
        for _ in 0..<4 { redbird_engine_render(e, 1024, &l, &r) }
        redbird_engine_set_parameter(e, 0x5009, 0)
        redbird_engine_set_parameter(e, 0x5009, 1)
        for _ in 0..<16 {
            redbird_engine_render(e, 1024, &l, &r)
            XCTAssertLessThan((l + r).map(abs).max()!, 0.000001)
        }
    }

}
