import XCTest
@testable import RedbirdReferenceDSP
final class ContractTests: XCTestCase {
    func testLongSmallAndInterruptedRampsKeepMoving() {
        var ramp = SmoothedValue()
        ramp.set(0.8, frames: 0); ramp.set(0, frames: 28_800_000)
        for _ in 0..<10000 { ramp.advance() }
        XCTAssertEqual(ramp.current, 0.8 * (1-Float(10000)/28_800_000), accuracy: 0.000001)
        let before = ramp.current
        ramp.set(before.nextUp, frames: 10000)
        for _ in 0..<8000 { ramp.advance() }
        XCTAssertEqual(ramp.current, before.nextUp)
        ramp.set(0.4, frames: 100)
        for _ in 0..<100 { ramp.advance() }
        XCTAssertEqual(ramp.current, 0.4); XCTAssertEqual(ramp.remaining, 0)
    }
    func testAddressesAreUniqueExplicitAndPreserved() {
        XCTAssertEqual(DSPParameter.s1Cutoff.rawValue, 0x1001)
        XCTAssertEqual(DSPParameter.s2Cutoff.rawValue, 0x2001)
        XCTAssertEqual(DSPParameter.fxMasterVolume.rawValue, 0x5000)
        XCTAssertEqual(Set(DSPParameter.allCases.map(\.rawValue)).count, DSPParameter.allCases.count)
        XCTAssertNil(DSPParameter(rawValue: 0xffff))
    }
    func testMIDIUsesNoteOffForZeroVelocityAndValidatesBytes() {
        let d = MIDIEventDecoder()
        let on = d.decode(status: 0x90, data1: 60, data2: 100, sampleOffset: 17)
        XCTAssertEqual(on?.kind, .noteOn); XCTAssertEqual(on?.unit, 0); XCTAssertEqual(on?.sampleOffset, 17)
        XCTAssertEqual(d.decode(status: 0x90, data1: 60, data2: 0)?.kind, .noteOff)
        XCTAssertEqual(d.decode(status: 0x99, data1: 36, data2: 100)?.kind, .drum)
        XCTAssertNil(d.decode(status: 0x90, data1: 255, data2: 127))
        XCTAssertNil(d.decode(status: 0xf0, data1: 0, data2: 0))
        XCTAssertNil(d.decode(status: 0x94, data1: 60, data2: 100))
    }
    func testCCAndPitchBendShareStableParameterContract() {
        let d = MIDIEventDecoder()
        let cc = d.decode(status: 0xb1, data1: 74, data2: 127)
        XCTAssertEqual(cc?.parameter, DSPParameter.s2Cutoff.rawValue); XCTAssertEqual(cc?.value, 1)
        XCTAssertEqual(d.decode(status: 0xe0, data1: 0, data2: 64)?.value, 0)
        XCTAssertEqual(d.decode(status: 0xb0, data1: 123, data2: 0)?.kind, .allNotesOff)
        XCTAssertNil(d.decode(status: 0xb0, data1: 119, data2: 0))
    }
    func testStateValidationRejectsUnknownSchemaNonfiniteAndUnknownParameters() throws {
        XCTAssertThrowsError(try EngineState(schemaVersion: 2, parameters: [:]).validate())
        XCTAssertThrowsError(try EngineState(parameters: [0xffff: 1]).validate())
        XCTAssertThrowsError(try EngineState(parameters: [DSPParameter.s1Cutoff.rawValue: .nan]).validate())
        XCTAssertEqual(DSPParameter.s1Cutoff.validated(2), 1)
        XCTAssertNil(DSPParameter.s1Cutoff.validated(.infinity))
    }
}
