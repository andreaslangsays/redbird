import XCTest
import RealtimeSupport
@testable import RedbirdCore
final class PatternPlaybackTests: XCTestCase {
    func testUnitsLaunchAtTheirOwnPatternEndAndContinueBeyondGlobalBar() {
        var rack = RackPatternSnapshot()
        let lengths = [3, 5, 7, 9]
        for unit in UnitID.allCases {
            rack.setPattern(FixedPattern(length: lengths[Int(unit.rawValue)]), unit: unit, id: PatternID(bank: 0, slot: 0)!)
            rack.setPattern(FixedPattern(length: 4), unit: unit, id: PatternID(bank: 0, slot: 1)!)
        }
        let playback = PatternPlayback()
        for tick in 0..<40 {
            if tick == 1 { for unit in UnitID.allCases { rack.select(unit: unit, id: PatternID(bank: 0, slot: 1)!) } }
            for unit in UnitID.allCases {
                let length = lengths[Int(unit.rawValue)]
                let item = playback.beginStep(rack: &rack.storage, unit: unit.rawValue)
                XCTAssertEqual(item.id, tick < length ? 0 : 1)
                XCTAssertEqual(item.step, tick < length ? tick : (tick-length)%4)
            }
        }
    }
    func testLiveEditsApplyWithoutLaunchingPendingSelectionAndStopCancelsOldCycle() {
        var rack = RackPatternSnapshot()
        let playback = PatternPlayback()
        _ = playback.beginStep(rack: &rack.storage, unit: 0)
        var edited = FixedPattern(length: 16)
        edited.setStep(1, midiNote: 72, accent: false, slide: false, rest: false)
        rack.setPattern(edited, unit: .tb303One, id: PatternID(bank: 0, slot: 0)!)
        rack.select(unit: .tb303One, id: PatternID(bank: 0, slot: 1)!)
        let next = playback.beginStep(rack: &rack.storage, unit: 0)
        XCTAssertEqual(next.id, 0); XCTAssertEqual(rt_step(next.pattern, UInt32(next.step)).note, 72)
        playback.reset()
        let restarted = playback.beginStep(rack: &rack.storage, unit: 0)
        XCTAssertEqual(restarted.id, 1); XCTAssertEqual(restarted.step, 0)
    }
}
