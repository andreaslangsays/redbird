import XCTest
@testable import RedbirdCore
final class LocalPlaybackTelemetryTests: XCTestCase {
    func testTelemetryFollowsActualLocalStepsAndPendingPatternLaunch() throws {
        let k = RenderKernel(backend: .nativeReference)
        try k.prepare(configuration: .init(sampleRate: 48000, maxFrames: 64), samples: RenderKernelTests.samples())
        var rack = RackPatternSnapshot()
        let lengths = [2,3,5,7]
        for unit in UnitID.allCases { rack.setPattern(FixedPattern(length: lengths[Int(unit.rawValue)]), unit: unit, id: PatternID(bank: 0, slot: 0)!) }
        _ = k.mailbox.publishPatternSnapshot(rack)
        _ = k.mailbox.trySubmit(RenderCommand(kind: 1, parameter: ParameterID.tempo.rawValue, value: 120))
        _ = k.mailbox.trySubmit(.play(generation: k.mailbox.transportGeneration))
        var l = [Float](repeating: 0, count: 64), r = l
        for offset in stride(from: 0, to: 18048, by: 64) {
            if offset == 64 { rack.select(unit: .tb303One, id: PatternID(bank: 0, slot: 1)!); _ = k.mailbox.publishPatternSnapshot(rack) }
            k.render(frameCount: 64, left: &l, right: &r, hostTime: UInt64(1_000_000_000+offset))
            let t = try XCTUnwrap(k.telemetry), tick = (offset+63)/6000
            XCTAssertEqual(t.blockHostTime, UInt64(1_000_000_000+offset))
            XCTAssertEqual(t.lastTickSampleClock, UInt64(tick*6000))
            for unit in 0..<4 {
                XCTAssertEqual(t.unitPositions[unit].step, unit == 0 && tick>=2 ? tick-2 : tick%lengths[unit])
                XCTAssertEqual(t.unitPositions[unit].pattern, unit == 0 && tick>=2 ? 1 : 0)
            }
        }
        k.mailbox.requestStop(); k.render(frameCount: 64, left: &l, right: &r)
        XCTAssertFalse(k.telemetry!.hasTriggered)
    }
}

extension LocalPlaybackTelemetryTests {
    private func kernel(_ backend: SoundEngineBackend = .cxxDirect) throws -> RenderKernel {
        let k = RenderKernel(backend: backend)
        try k.prepare(configuration: .init(sampleRate: 48000, maxFrames: 1024), samples: RenderKernelTests.samples())
        _ = k.mailbox.trySubmit(.init(kind: 1, parameter: ParameterID.tempo.rawValue, value: 120))
        return k
    }
    private func render(_ k: RenderKernel, _ frames: Int) {
        var remaining = frames
        var l = [Float](repeating: 0, count: 1024), r = l
        while remaining > 0 {
            let count = min(1024, remaining)
            k.render(frameCount: count, left: &l, right: &r)
            remaining -= count
        }
    }
    func testLatestQueuedOverrideAndSamePatternRepeat() throws {
        let k = try kernel()
        var rack = RackPatternSnapshot(), current = FixedPattern(length: 3), next = FixedPattern(length: 3)
        current.engineOverride = .mini3
        next.engineOverride = .junoDCO
        rack.setPattern(current, unit: .tb303One, id: PatternID(bank: 0, slot: 0)!)
        rack.setPattern(next, unit: .tb303One, id: PatternID(bank: 0, slot: 1)!)
        _ = k.mailbox.publishPatternSnapshot(rack)
        _ = k.mailbox.trySubmit(.play(generation: k.mailbox.transportGeneration))
        render(k, 6001)
        rack.select(unit: .tb303One, id: PatternID(bank: 0, slot: 1)!)
        for engine in [SynthEngineKind.supersaw, .fm2] {
            next.engineOverride = engine
            rack.setPattern(next, unit: .tb303One, id: PatternID(bank: 0, slot: 1)!)
            _ = k.mailbox.publishPatternSnapshot(rack)
        }
        render(k, 11999)
        XCTAssertEqual(k.telemetry?.synthEngineOne, .mini3)
        render(k, 1)
        XCTAssertEqual(k.telemetry?.synthEngineOne, .fm2)
        next.engineOverride = .wavetable
        rack.setPattern(next, unit: .tb303One, id: PatternID(bank: 0, slot: 1)!)
        _ = k.mailbox.publishPatternSnapshot(rack)
        render(k, 17999)
        XCTAssertEqual(k.telemetry?.synthEngineOne, .fm2)
        render(k, 1)
        XCTAssertEqual(k.telemetry?.synthEngineOne, .wavetable)
        next.engineOverride = nil
        rack.setPattern(next, unit: .tb303One, id: PatternID(bank: 0, slot: 1)!)
        _ = k.mailbox.publishPatternSnapshot(rack)
        _ = k.mailbox.trySubmit(.init(kind: 1, parameter: ParameterID.s1Engine.rawValue, value: 2))
        render(k, 17999)
        XCTAssertEqual(k.telemetry?.synthEngineOne, .wavetable)
        render(k, 1)
        XCTAssertEqual(k.telemetry?.synthEngineOne, .junoDCO)
    }
    func testStopStartAndRewindResolveSelectedEngine() throws {
        let k = try kernel()
        var rack = RackPatternSnapshot(), p = FixedPattern(length: 3)
        p.engineOverride = .mini3
        rack.setPattern(p, unit: .tb303One, id: PatternID(bank: 0, slot: 0)!)
        p.engineOverride = .supersaw
        rack.setPattern(p, unit: .tb303One, id: PatternID(bank: 0, slot: 1)!)
        _ = k.mailbox.publishPatternSnapshot(rack)
        _ = k.mailbox.trySubmit(.play(generation: k.mailbox.transportGeneration))
        render(k, 6001)
        rack.select(unit: .tb303One, id: PatternID(bank: 0, slot: 1)!)
        _ = k.mailbox.publishPatternSnapshot(rack)
        render(k, 1)
        XCTAssertEqual(k.telemetry?.synthEngineOne, .mini3)
        k.mailbox.requestStop()
        render(k, 1)
        XCTAssertEqual(k.telemetry?.synthEngineOne, .supersaw)
        _ = k.mailbox.trySubmit(.play(generation: k.mailbox.transportGeneration))
        render(k, 1)
        XCTAssertEqual(k.telemetry?.synthEngineOne, .supersaw)
        XCTAssertEqual(k.telemetry?.unitPositions[0].step, 0)
        rack.select(unit: .tb303One, id: PatternID(bank: 0, slot: 0)!)
        _ = k.mailbox.publishPatternSnapshot(rack)
        _ = k.mailbox.trySubmit(.init(kind: 3, generation: k.mailbox.transportGeneration))
        render(k, 6001)
        XCTAssertEqual(k.telemetry?.synthEngineOne, .mini3)
        XCTAssertEqual(k.telemetry?.unitPositions[0].step, 0)
    }
    func testAllBackendsReportTheirActualEngine() throws {
        for backend in SoundEngineBackend.allCases {
            let k = try kernel(backend)
            var rack = RackPatternSnapshot(), p = FixedPattern()
            p.engineOverride = .wavetable
            rack.setPattern(p, unit: .tb303One, id: PatternID(bank: 0, slot: 0)!)
            p.engineOverride = .junoDCO
            rack.setPattern(p, unit: .tb303Two, id: PatternID(bank: 0, slot: 0)!)
            _ = k.mailbox.publishPatternSnapshot(rack)
            _ = k.mailbox.trySubmit(.play(generation: k.mailbox.transportGeneration))
            render(k, 64)
            XCTAssertEqual(k.telemetry?.synthEngineOne, backend == .cxxDirect ? .wavetable : .tb303)
            XCTAssertEqual(k.telemetry?.synthEngineTwo, backend == .cxxDirect ? .junoDCO : .tb303)
        }
    }
}

extension LocalPlaybackTelemetryTests {
    func testFineBeatTelemetryAdvancesFromAudioAndResets() throws {
        let k = try kernel()
        var rack = RackPatternSnapshot(), p = FixedPattern(length: 3)
        p.engineOverride = .mini3
        rack.setPattern(p, unit: .tb303One, id: PatternID(bank: 0, slot: 0)!)
        rack.setSynthPattern(try FixedSynthPattern(pattern: TB303Pattern(stepCount: 3, freeNotes: [])), unit: .tb303One, id: PatternID(bank: 0, slot: 0)!)
        _ = k.mailbox.publishPatternSnapshot(rack)
        _ = k.mailbox.trySubmit(.play(generation: k.mailbox.transportGeneration))
        render(k, 3288)
        XCTAssertEqual(k.telemetry!.synthBeatOne, 0.137, accuracy: 1e-9)
        XCTAssertEqual(k.telemetry!.synthBeatTwo, 0.137, accuracy: 1e-9)
        render(k, 18001 - 3288)
        XCTAssertEqual(k.telemetry!.synthBeatOne, 1.0/24000, accuracy: 1e-9)
        k.mailbox.requestStop(); render(k, 1)
        XCTAssertEqual(k.telemetry!.synthBeatOne, 0)
    }
}
