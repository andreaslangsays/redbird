import XCTest
@testable import RedbirdCore

final class RenderKernelTests: XCTestCase {
    static func samples() throws -> PreparedSampleLibrary {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try prepareSamples(urls: Dictionary(uniqueKeysWithValues: (1000...1045).map { ($0, root.appendingPathComponent("Sources/Assets/Audio/\($0)")) }))
    }
    func testConfigurationRejectsInvalidValues() throws {
        let k = RenderKernel()
        let samples = try Self.samples()
        for config in [RenderConfiguration(sampleRate: 0, maxFrames: 512), .init(sampleRate: .nan, maxFrames: 512), .init(sampleRate: 44100, maxFrames: 0), .init(sampleRate: 44100, maxFrames: 512, minimumBPM: 240, maximumBPM: 20)] {
            XCTAssertThrowsError(try k.prepare(configuration: config, samples: samples))
        }
    }
    func testUnpreparedKernelAndOversizedBlockAreSilent() throws {
        let k = RenderKernel()
        var l = [Float](repeating: 99, count: 1025); var r = l
        k.render(frameCount: l.count, left: &l, right: &r)
        XCTAssertTrue(l.allSatisfy { $0 == 0 })
        try k.prepare(configuration: .init(sampleRate: 44100, maxFrames: 1024), samples: Self.samples())
        l = [Float](repeating: 99, count: 1025); r = l
        k.render(frameCount: l.count, left: &l, right: &r)
        XCTAssertTrue(l.allSatisfy { $0 == 0 })
    }
    func testRenderIsIndependentOfBlockPartition() throws {
        let samples = try Self.samples()
        func render(block: Int, rate: Double) throws -> [Float] {
            let k = RenderKernel()
            try k.prepare(configuration: .init(sampleRate: rate, maxFrames: 1024), samples: samples)
            var rack = RackPatternSnapshot(); var p = FixedPattern()
            for s in 0..<16 { p.setStep(s, midiNote: 36 + s, accent: true, slide: s % 3 == 0, rest: false) }
            rack.setPattern(p, unit: .tb303One, id: PatternID(bank: 0, slot: 0)!)
            _ = k.mailbox.publishPatternSnapshot(rack)
            XCTAssertTrue(k.mailbox.trySubmit(.play(generation: k.mailbox.transportGeneration)))
            var output: [Float] = []; var l = [Float](repeating: 0, count: block); var r = l
            for _ in 0..<(8192 / block) { k.render(frameCount: block, left: &l, right: &r); output += l }
            return output
        }
        for rate in [44100.0, 48000.0] {
            let reference = try render(block: 1024, rate: rate)
            for block in [64, 128, 256, 512] { XCTAssertEqual(try render(block: block, rate: rate), reference) }
        }
    }
    func testOneHundredPrepareStopShutdownLifetimes() throws {
        let samples = try Self.samples()
        for _ in 0..<100 {
            let k = RenderKernel()
            try k.prepare(configuration: .init(sampleRate: 44100, maxFrames: 512), samples: samples)
            _ = k.mailbox.trySubmit(.play(generation: k.mailbox.transportGeneration))
            var l = [Float](repeating: 0, count: 512); var r = l
            k.render(frameCount: 512, left: &l, right: &r)
            k.mailbox.requestStop(); k.render(frameCount: 512, left: &l, right: &r)
            XCTAssertFalse(k.telemetry?.isPlaying ?? true)
        }
    }
    func testTempoAcknowledgementMeasuresProductionTiming() throws {
        let k = RenderKernel(); try k.prepare(configuration: .init(sampleRate: 44100, maxFrames: 64), samples: Self.samples())
        _ = k.mailbox.trySubmit(RenderCommand(kind: 1, parameter: ParameterID.tempo.rawValue, value: 120, revision: 7))
        var rack = RackPatternSnapshot(); rack.revision = 200
        _ = k.mailbox.publishPatternSnapshot(rack)
        var l = [Float](repeating: 0, count: 64); var r = l
        k.render(frameCount: 64, left: &l, right: &r)
        XCTAssertEqual(k.telemetry?.samplesPerStep, 5512.5)
        XCTAssertEqual(k.telemetry?.acceptedRevision, 7)
        XCTAssertEqual(k.telemetry?.acceptedRackRevision, 200)
    }
    func testConfiguredTempoRangeIsRespected() throws {
        let k = RenderKernel(); try k.prepare(configuration: .init(sampleRate: 48000, maxFrames: 64, minimumBPM: 100, maximumBPM: 120), samples: Self.samples())
        _ = k.mailbox.trySubmit(RenderCommand(kind: 1, parameter: ParameterID.tempo.rawValue, value: 40))
        var l = [Float](repeating: 0, count: 64); var r = l
        k.render(frameCount: 64, left: &l, right: &r)
        XCTAssertEqual(k.telemetry?.samplesPerStep, 7200)
    }
    func testCoreKeepsCompressorExclusiveAndPCFRoutesIndependentWithoutUIObservers() throws {
        let k = RenderKernel(); try k.prepare(configuration: .init(sampleRate: 44100, maxFrames: 64), samples: Self.samples())
        for id in [ParameterID.s1PcfOn, .d8PcfOn, .d9CompOn, .fxMasterCompOn] {
            _ = k.mailbox.trySubmit(RenderCommand(kind: 1, parameter: id.rawValue, value: 1))
        }
        var l = [Float](repeating: 0, count: 64); var r = l
        k.render(frameCount: 64, left: &l, right: &r)
        XCTAssertEqual(k.telemetry?.pcfRoutingMask, 5)
        XCTAssertEqual(k.telemetry?.compressorRoutingMask, 16)
    }
    func testAllFourUnitsProduceAudioThroughProductionKernel() throws {
        let samples = try Self.samples()
        for unit in UnitID.allCases {
            let k = RenderKernel(); try k.prepare(configuration: .init(sampleRate: 44100, maxFrames: 256), samples: samples)
            var rack = RackPatternSnapshot(); var p = FixedPattern()
            if unit.rawValue < 2 { p.setStep(0, midiNote: 36, accent: true, slide: false, rest: false) }
            else { p.setHit(instrument: 1, step: 0, value: 2) }
            rack.setPattern(p, unit: unit, id: PatternID(bank: 0, slot: 0)!)
            _ = k.mailbox.publishPatternSnapshot(rack)
            _ = k.mailbox.trySubmit(.play(generation: k.mailbox.transportGeneration))
            var l = [Float](repeating: 0, count: 256); var r = l
            k.render(frameCount: 256, left: &l, right: &r)
            XCTAssertGreaterThan(l.map { abs($0) }.max() ?? 0, 0, "No output from \(unit)")
            XCTAssertTrue(l.allSatisfy(\.isFinite)); XCTAssertTrue(r.allSatisfy(\.isFinite))
        }
    }
    func testNewPlayAfterStopDuringDrainSurvivesFinalGenerationCheck() throws {
        let k = RenderKernel()
        try k.prepare(configuration: .init(sampleRate: 44100, maxFrames: 64), samples: Self.samples())
        // Model a Stop arriving after block-entry generation reconciliation.
        k.mailbox.requestStop()
        k.consumeTransport(RenderCommand.play(generation: k.mailbox.transportGeneration).storage,
                           currentGeneration: k.mailbox.transportGeneration)
        var l = [Float](repeating: 0, count: 64); var r = l
        k.render(frameCount: 64, left: &l, right: &r)
        XCTAssertTrue(k.telemetry?.isPlaying ?? false)
    }
    func testFullQueueStopCannotReplayOldTransport() throws {
        let k = RenderKernel(); try k.prepare(configuration: .init(sampleRate: 44100, maxFrames: 64), samples: Self.samples())
        for _ in 0..<1024 { _ = k.mailbox.trySubmit(.play(generation: k.mailbox.transportGeneration)) }
        k.mailbox.requestStop()
        var l = [Float](repeating: 0, count: 64); var r = l
        k.render(frameCount: 64, left: &l, right: &r)
        XCTAssertFalse(k.telemetry?.isPlaying ?? true)
        XCTAssertTrue(l.allSatisfy { $0 == 0 })
    }
}
