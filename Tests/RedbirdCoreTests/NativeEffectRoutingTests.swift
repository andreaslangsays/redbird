import XCTest
import RedbirdNativeEngine

final class NativeEffectRoutingTests: XCTestCase {
    private func signal(power: Bool, masterRoute: Bool) throws -> [Float] {
        let e = try XCTUnwrap(redbird_engine_create(48000, 512))
        defer { redbird_engine_destroy(e) }
        let sample = [Float](repeating: 0.8, count: 8192)
        redbird_engine_load_sample(e, 1000, sample, Int32(sample.count), 48000)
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
            let echoFrame = Int(rate * 12)
            var firstEcho: Int?
            var l = [Float](repeating: 0, count: 1024), r = l
            for offset in stride(from: 0, through: echoFrame, by: 1024) {
                redbird_engine_render(e, 1024, &l, &r)
                for i in l.indices where offset + i > 10 && abs(l[i]) > 0.001 {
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
