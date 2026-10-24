import XCTest
@testable import RedbirdReferenceDSP
final class EngineTests: XCTestCase {
    func makeEngine(rate: Double = 48000) throws -> ReferenceEngine {
        try ReferenceEngine(sampleRate: rate,maxFrames: 1024,samples: TestSampleOwner().bank())
    }
    func render(_ engine: ReferenceEngine, count: Int, events: [DSPEvent] = []) -> ([Float],RenderStats) {
        var l=Array(repeating: Float(99),count: count), r=l
        let result=events.withUnsafeBufferPointer { e in engine.render(frameCount: count,left: &l,right: &r,events: e) }
        return (l,result)
    }
    func testSampleAccurateNotesAndRampsCrossBlockBoundaries() throws {
        let e=try makeEngine()
        let first=render(e,count: 64,events: [DSPEvent(sampleOffset: 17,kind: .noteOn,value: 1,note: 36),
            DSPEvent(sampleOffset: 32,kind: .parameter,parameter: DSPParameter.s1Volume.rawValue,value: 0,duration: 96)])
        XCTAssertEqual(first.1.status,.ok); XCTAssertTrue(first.0[..<17].allSatisfy { $0 == 0 })
        XCTAssertGreaterThan(first.0[17...].map(abs).max() ?? 0,0)
        XCTAssertEqual(e.currentValue(.s1Volume), Float(0.8)*(2/3), accuracy: 0.0001)
        _=render(e,count: 64); XCTAssertEqual(e.currentValue(.s1Volume),0)
    }
    func testOutputAndAutomationArePartitionIndependent() throws {
        func run(_ block: Int) throws -> [Float] {
            let e=try makeEngine();var out:[Float]=[]
            for offset in stride(from:0,to:4096,by:block) {
                var events:[DSPEvent]=[]
                if offset == 0 { events.append(DSPEvent(kind: .noteOn,value: 1,note: 36));events.append(DSPEvent(kind: .parameter,parameter: DSPParameter.s1Cutoff.rawValue,value: 0.9,duration: 1400)) }
                out += render(e,count:block,events:events).0
            }
            return out
        }
        XCTAssertEqual(try run(64),try run(1024))
    }
    func testMalformedEventsRejectWholeBlockWithoutAdvancing() throws {
        let e=try makeEngine()
        for events in [[DSPEvent(sampleOffset: 64,kind: .noteOn,value: 1,note: 36)],
                       [DSPEvent(kind: .parameter,parameter: 0xffff,value: 1)],
                       [DSPEvent(kind: .noteOn,unit: 2,value: 1,note: 36)],
                       [DSPEvent(sampleOffset: 20,kind: .noteOn,value: 1,note: 36),DSPEvent(sampleOffset: 10,kind: .noteOff,note: 36)],
                       Array(repeating:DSPEvent(kind:.noteOn,value:1,note:36),count:1025)] {
            let result=render(e,count:64,events:events)
            XCTAssertEqual(result.1.status,.invalidEvents); XCTAssertTrue(result.0.allSatisfy { $0 == 0 });XCTAssertEqual(e.sampleTime,0)
        }
    }
    func testStateRoundtripIsTransactionalAndInstancesAreIndependent() throws {
        let a=try makeEngine(), b=try makeEngine()
        a.setParameter(.s1Cutoff,value:0.85)
        let encoded=try JSONEncoder().encode(a.state())
        try b.restore(JSONDecoder().decode(EngineState.self,from:encoded))
        XCTAssertEqual(a.currentValue(.s1Cutoff),b.currentValue(.s1Cutoff))
        XCTAssertThrowsError(try b.restore(EngineState(parameters:[0xffff:1])))
        XCTAssertEqual(b.currentValue(.s1Cutoff),0.85)
        _=render(a,count:256,events:[DSPEvent(kind:.noteOn,value:1,note:36)])
        XCTAssertTrue(render(b,count:256).0.allSatisfy { $0 == 0 })
        a.reset();XCTAssertTrue(render(a,count:256).0.allSatisfy { $0 == 0 })
    }
    func testStateRejectsConflictingExclusiveRoutesTransactionally() throws {
        let e = try makeEngine()
        e.setParameter(.s1Cutoff, value: 0.85)
        for routes in [[DSPParameter.s1CompOn: Float(1), .fxMasterCompOn: 1]] {
            let values = Dictionary(uniqueKeysWithValues: routes.map { ($0.key.rawValue, $0.value) })
            XCTAssertThrowsError(try e.restore(EngineState(parameters: values)))
            XCTAssertEqual(e.currentValue(.s1Cutoff), 0.85)
        }
    }
    func testPCFMuteAndBypassDiscardStoredAudio() throws {
        for transition in 0..<2 {
            let e = try makeEngine()
            e.setParameter(.fxPcfOn, value: 1); e.setParameter(.s1PcfOn, value: 1)
            e.setParameter(.fxPcfFreq, value: 0); e.setParameter(.fxPcfQ, value: 1); e.setParameter(.fxPcfAmt, value: 0)
            _ = render(e, count: 512, events: [DSPEvent(kind: .noteOn, value: 1, note: 36)])
            e.silenceSources()
            if transition == 0 { e.setParameter(.s1IsMixOn, value: 0) }
            if transition == 1 {
                e.setParameter(.fxPcfOn, value: 0)
                _ = render(e, count: 1024)
                e.setParameter(.fxPcfOn, value: 1)
            }
            XCTAssertTrue(render(e, count: 512).0.allSatisfy { $0 == 0 }, "transition \(transition)")
        }
    }
    func testPCFFilterDrainsDuringLongMuteBeforeUnmute() throws {
        let engine = try makeEngine()
        for (id, value): (DSPParameter, Float) in [(.fxPcfOn, 1), (.s1PcfOn, 1), (.fxPcfFreq, 0), (.fxPcfQ, 1), (.fxPcfAmt, 0)] {
            engine.setParameter(id, value: value)
        }
        _ = render(engine, count: 512, events: [DSPEvent(kind: .noteOn, value: 1, note: 36)])
        engine.silenceSources()
        engine.setParameter(.s1IsMixOn, value: 0)
        for _ in 0..<500 {
            XCTAssertTrue(render(engine, count: 512).0.allSatisfy { $0 == 0 })
        }
        engine.setParameter(.s1IsMixOn, value: 1)
        XCTAssertLessThan(render(engine, count: 512).0.map(abs).max() ?? 0, 0.0000001,
                          "A PCF with no audible source must drain, rather than freeze and replay stored ringing")
    }

    func testInactiveFractionalRouteDoesNotClearActiveRouteAndRestoresDeterministically() throws {
        let e = try makeEngine()
        e.setParameter(.s1PcfOn, value: 1); e.setParameter(.d8PcfOn, value: 0.25)
        XCTAssertEqual(e.currentValue(.s1PcfOn), 1)
        let state = EngineState(parameters: [DSPParameter.s1PcfOn.rawValue: 1, DSPParameter.d8PcfOn.rawValue: 0.25])
        for _ in 0..<16 {
            try e.restore(state)
            XCTAssertEqual(e.currentValue(.s1PcfOn), 1); XCTAssertEqual(e.currentValue(.d8PcfOn), 0.25)
        }
    }
    func testDelayBypassDiscardsPendingTailBeforeReenable() throws {
        let e = try makeEngine()
        e.setParameter(.tempo, value: 240)
        e.setParameter(.fxDelayOn, value: 1)
        e.setParameter(.fxDelaySteps, value: 1)
        e.setParameter(.d8DelaySend, value: 1)
        _ = render(e, count: 512, events: [DSPEvent(kind: .drum, unit: 2, value: 1, note: 1, flags: 1)])
        e.silenceSources()
        e.setParameter(.fxDelayOn, value: 0)
        _ = render(e, count: 64)
        e.setParameter(.fxDelayOn, value: 1)
        for _ in 0..<8 { XCTAssertTrue(render(e, count: 512).0.allSatisfy { $0 == 0 }) }
    }
    func testFullRackExtremeMixMuteAndStopRespectCeiling() throws {
        let e=try makeEngine()
        e.setParameter(.fxDelayOn,value:1);e.setParameter(.fxDelayFeedback,value:1)
        e.setParameter(.s1Resonance,value:1);e.setParameter(.s2Resonance,value:1)
        var events=[DSPEvent(kind:.noteOn,unit:0,value:1,note:36),DSPEvent(kind:.noteOn,unit:1,value:1,note:48)]
        for unit:UInt8 in [2,3] { for i in 1...11 { events.append(DSPEvent(kind:.drum,unit:unit,value:1,note:UInt8(i),flags:1)) } }
        for block in 0..<64 {
            let result=render(e,count:1024,events:block==0 ? events : [])
            XCTAssertEqual(result.1.status,.ok);XCTAssertTrue(result.0.allSatisfy { $0.isFinite && abs($0)<=OutputGuard.ceiling })
        }
        e.setParameter(.s1IsMixOn,value:0);e.setParameter(.s2IsMixOn,value:0);e.setParameter(.d8IsMixOn,value:0);e.setParameter(.d9IsMixOn,value:0);e.setParameter(.fxDelayOn,value:0)
        XCTAssertTrue(render(e,count:256).0.allSatisfy { $0 == 0 })
        e.reset();XCTAssertEqual(e.sampleTime,0)
    }
}
