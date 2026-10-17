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

}
