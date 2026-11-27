import XCTest
@testable import RedbirdCore

final class OriginalDrumDynamicsTests: XCTestCase {
    // Independent landmarks from the original 808/909 step dispatchers.
    // Use the actual bundled PCM and the production pattern scheduler.
    func testOriginalSamplesUseOriginalStepAndAccentGain() throws {
        let samples = try RenderKernelTests.samples()
        for (unit, value, accented, gain): (UInt8, UInt8, Bool, Float) in [
            (2,1,false,1), (2,1,true,2.96875),
            (3,1,false,0.8), (3,2,false,2),
            (3,1,true,2.375), (3,2,true,5.9375)
        ] {
            let pattern = try CxxDirectAdapter(sampleRate:44100,maxFrames:512,samples:samples)
            let reference = try CxxDirectAdapter(sampleRate:44100,maxFrames:512,samples:samples)
            for adapter in [pattern,reference] {
                adapter.setParameter(unit == 2 ? .d8AccentLevel : .d9AccentLevel,value:63.0/127)
            }
            var rack = RackPatternSnapshot(), empty = RackPatternSnapshot(), hit = FixedPattern()
            hit.setHit(instrument:1,step:0,value:value)
            if accented { hit.setHit(instrument:0,step:0,value:1) }
            rack.setPattern(hit,unit:unit == 2 ? .tr808 : .tr909,id:PatternID(bank:0,slot:0)!)
            reference.liveNoteOn(unit:Int(unit),note:1,velocity:gain)
            pattern.start()
            var l=[Float](repeating:0,count:512),r=l,expected=l,expectedR=l
            _=pattern.render(frameCount:512,left:&l,right:&r,rack:&rack.storage,playing:true,bpm:120,shuffle:0)
            _=reference.render(frameCount:512,left:&expected,right:&expectedR,rack:&empty.storage,playing:false,bpm:120,shuffle:0)
            let difference=zip(l,expected).map { abs($0-$1) }.max() ?? 0
            XCTAssertGreaterThan(expected.map(abs).max() ?? 0,0)
            XCTAssertLessThan(difference,1e-7,"unit \(unit), hit \(value), accent \(accented): wrong step gain")
        }
    }

    func testHighFlamKeepsItsAccentAndRepeats() throws {
        let samples = try RenderKernelTests.samples()
        func render(_ hit: UInt8) throws -> [Float] {
            let adapter = try CxxDirectAdapter(sampleRate: 44100, maxFrames: 1024, samples: samples)
            adapter.setParameter(.d9FlamTime, value: 0)
            var pattern = FixedPattern()
            pattern.setHit(instrument: 2, step: 0, value: hit)
            var rack = RackPatternSnapshot()
            rack.setPattern(pattern, unit: .tr909, id: PatternID(bank: 0, slot: 0)!)
            XCTAssertNotNil(EngineMailbox().publishPatternSnapshot(rack))
            adapter.start()
            var left = [Float](repeating: 0, count: 1024), right = left
            _ = adapter.render(frameCount: 1024, left: &left, right: &right, rack: &rack.storage,
                               playing: true, bpm: 120, shuffle: 0)
            return left
        }

        let low = try render(1), lowFlam = try render(3)
        let high = try render(2), highFlam = try render(4)
        XCTAssertTrue(high.prefix(192).elementsEqual(highFlam.prefix(192)))
        XCTAssertTrue(low.prefix(192).elementsEqual(lowFlam.prefix(192)))
        XCTAssertFalse(lowFlam.prefix(192).elementsEqual(highFlam.prefix(192)))
        XCTAssertTrue(highFlam.prefix(256).elementsEqual(high.prefix(256)))
        XCTAssertFalse(highFlam.dropFirst(256).elementsEqual(high.dropFirst(256)))
    }
}
