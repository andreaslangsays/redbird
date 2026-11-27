import XCTest
import RedbirdNativeEngine

final class SynthEngineTests: XCTestCase {
    func testEveryEngineIsDistinctFiniteAndReleases() throws {
        var fingerprints: Set<Double> = []
        for rate in [44100.0, 48000, 96000] {
            for mode in 1...5 {
                let e = try XCTUnwrap(redbird_engine_create(rate, 1024)); defer { redbird_engine_destroy(e) }
                redbird_engine_set_parameter(e, 0x7100, Float(mode))
                redbird_engine_set_parameter(e, 0x7102, 0)
                redbird_engine_trigger_bass(e, 0, 60, 1, false, false)
                var l = [Float](repeating: 0, count: 1024), r = l
                for _ in 0..<3 { redbird_engine_render(e, 1024, &l, &r) }
                XCTAssertTrue(l.allSatisfy { $0.isFinite && abs($0) <= 0.892 })
                XCTAssertGreaterThan(l.map(abs).max()!, 0.0001)
                if rate == 48000 { fingerprints.insert(l.enumerated().reduce(0) { $0 + Double($1.element) * Double($1.offset + 1) }) }
                redbird_engine_note_off_bass(e, 0, 60)
                for _ in 0..<40 { redbird_engine_render(e, 1024, &l, &r) }
                XCTAssertLessThan(l.map(abs).max()!, 0.0001)
            }
        }
        XCTAssertEqual(fingerprints.count, 5)
    }
    func testPartitionAndLiveParameterChanges() throws {
        for mode in 1...5 {
            let a = try XCTUnwrap(redbird_engine_create(48000, 1024)), b = try XCTUnwrap(redbird_engine_create(48000, 1024))
            defer { redbird_engine_destroy(a); redbird_engine_destroy(b) }
            for e in [a,b] { redbird_engine_set_parameter(e, 0x7100, Float(mode)); redbird_engine_trigger_bass(e, 0, 48, 1, false, false) }
            var l = [Float](repeating:0,count:1024),r=l,expected=l,other=l
            redbird_engine_render(a, 1024, &l, &r)
            expected.withUnsafeMutableBufferPointer { lp in other.withUnsafeMutableBufferPointer { rp in
                for offset in stride(from:0,to:1024,by:64) { redbird_engine_render(b, 64, lp.baseAddress!+offset, rp.baseAddress!+offset) }
            } }
            XCTAssertEqual(l,expected)
            redbird_engine_set_parameter(a,0x7104,0.9)
            redbird_engine_render(a,1024,&l,&r);redbird_engine_render(b,1024,&expected,&other)
            XCTAssertNotEqual(l,expected)
        }
    }
    func testPanicDuringEngineTransitionIsSilent() throws {
        let e=try XCTUnwrap(redbird_engine_create(48000,1024));defer{redbird_engine_destroy(e)}
        var l=[Float](repeating:0,count:1024),r=l
        redbird_engine_trigger_bass(e,0,60,1,false,false)
        redbird_engine_render(e,1024,&l,&r)
        redbird_engine_set_parameter(e,0x7100,2)
        redbird_engine_all_notes_off(e)
        redbird_engine_render(e,1024,&l,&r)
        XCTAssertLessThan(l.map(abs).max()!,0.000001)
    }

    func testEngineCharacterChangesOnlyModernEngines() throws {
        for mode in 0...5 {
            func render(address: UInt32? = nil, value: Float = 0) throws -> [Float] {
                let engine = try XCTUnwrap(redbird_engine_create(48_000, 1024))
                defer { redbird_engine_destroy(engine) }
                redbird_engine_set_parameter(engine, 0x7100, Float(mode))
                if let address {
                    redbird_engine_set_parameter(engine, address + UInt32(mode), value)
                    XCTAssertEqual(redbird_engine_get_parameter(engine, address + UInt32(mode)), value)
                }
                redbird_engine_trigger_bass(engine, 0, 48, 1, false, false)
                var left = [Float](repeating: 0, count: 1024), right = left
                redbird_engine_render(engine, 1024, &left, &right)
                return left
            }
            let baseline = try render()
            var controls: [(UInt32, Float)] = [(0x7050, 0.8), (0x7060, 0.8), (0x7070, 1)]
            if mode == 2 || mode == 5 { controls.append((0x7080, 4)) }
            for (address, value) in controls {
                let edited = try render(address: address, value: value)
                XCTAssertTrue(edited.allSatisfy(\.isFinite))
                if mode == 0 {
                    XCTAssertEqual(edited, baseline, "OpenRB has a fixed oscillator and signal path")
                } else {
                    XCTAssertTrue(zip(edited, baseline).contains { abs($0 - $1) > 0.000001 },
                                  "Engine \(mode), parameter \(address)")
                }
                if address == 0x7060 { XCTAssertEqual(edited, try render(address: address, value: value)) }
            }
        }
    }
}
