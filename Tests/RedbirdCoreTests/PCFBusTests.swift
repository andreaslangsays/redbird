import XCTest
@testable import RedbirdCore

final class PCFBusTests: XCTestCase {
    func testAllBackendsRetainIndependentPCFRoutes() throws {
        let samples = try RenderKernelTests.samples()
        for backend in SoundEngineBackend.allCases {
            let kernel = RenderKernel(backend: backend)
            try kernel.prepare(configuration: .init(sampleRate: 48000, maxFrames: 64), samples: samples)
            for id in [ParameterID.s1PcfOn, .s2PcfOn, .d8PcfOn, .d9PcfOn] {
                XCTAssertTrue(kernel.mailbox.trySubmit(.init(kind: 1, parameter: id.rawValue, value: 1)))
            }
            var left = [Float](repeating: 0, count: 64), right = left
            kernel.render(frameCount: 64, left: &left, right: &right)
            XCTAssertEqual(kernel.telemetry?.pcfRoutingMask, 15, "\(backend)")
        }
    }

    func testTwoEqualSourcesMatchOneSourceAtTheirCombinedLevel() throws {
        let samples = try RenderKernelTests.samples()
        for backend in SoundEngineBackend.allCases {
            func signal(twoSources: Bool) throws -> [Float] {
                let kernel = RenderKernel(backend: backend)
                try kernel.prepare(configuration: .init(sampleRate: 48000, maxFrames: 512), samples: samples)
                for (id, value) in [(ParameterID.fxPcfOn, Float(1)), (.fxPcfFreq, 0.15), (.fxPcfAmt, 0.7), (.fxPcfQ, 0.3), (.s1PcfOn, 1), (.s2PcfOn, twoSources ? 1 : 0), (.s1Volume, backend == .cxxDirect ? 1 : twoSources ? 0.3 : 0.6), (.s2Volume, twoSources ? (backend == .cxxDirect ? 1 : 0.3) : 0)] {
                    _ = kernel.mailbox.trySubmit(.init(kind: 1, parameter: id.rawValue, value: value))
                }
                if backend == .cxxDirect {
                    // Original faders are logarithmic/quantized: doubling a knob
                    // value does not double gain. Exact half gains use dB trims.
                    _ = kernel.mailbox.trySubmit(.init(kind: 1, parameter: ParameterID.trim303One.rawValue, value: twoSources ? -6.0205999 : 0))
                    _ = kernel.mailbox.trySubmit(.init(kind: 1, parameter: ParameterID.trim303Two.rawValue, value: -6.0205999))
                }
                var left = [Float](repeating: 0, count: 512), right = left
                // Settle parameter ramps before the note and PCF clock begin.
                for _ in 0..<8 { kernel.render(frameCount: 512, left: &left, right: &right) }
                var rack = RackPatternSnapshot(), pattern = FixedPattern()
                pattern.setStep(0, midiNote: 36, accent: false, slide: false, rest: false)
                rack.setPattern(pattern, unit: .tb303One, id: PatternID(bank: 0, slot: 0)!)
                rack.setPattern(pattern, unit: .tb303Two, id: PatternID(bank: 0, slot: 0)!)
                _ = kernel.mailbox.publishPatternSnapshot(rack)
                _ = kernel.mailbox.trySubmit(.play(generation: kernel.mailbox.transportGeneration))
                var result: [Float] = []
                for _ in 0..<8 {
                    kernel.render(frameCount: 512, left: &left, right: &right)
                    XCTAssertTrue(left.allSatisfy(\.isFinite)); result += left
                }
                return result
            }
            let single = try signal(twoSources: false), combined = try signal(twoSources: true)
            XCTAssertGreaterThan(single.map(abs).max() ?? 0, 0)
            let maximumDifference = zip(single, combined).map { abs($0 - $1) }.max() ?? 0
            XCTAssertLessThan(maximumDifference, 0.00002, "\(backend): shared bus must advance its filter and envelope once per sample")
        }
    }

    func testLegacyPCFEnvelopeContinuesWhileNoSourceIsRouted() throws {
        let samples = try RenderKernelTests.samples()
        func signal(initiallyRouted: Bool) throws -> [Float] {
            let kernel = RenderKernel(backend: .legacy)
            try kernel.prepare(configuration: .init(sampleRate: 48000, maxFrames: 512), samples: samples)
            for (id, value) in [(ParameterID.fxPcfOn, Float(1)), (.fxPcfFreq, 0.1), (.fxPcfAmt, 1), (.fxPcfDec, 0.1), (.s1PcfOn, initiallyRouted ? 1 : 0)] {
                _ = kernel.mailbox.trySubmit(.init(kind: 1, parameter: id.rawValue, value: value))
            }
            _ = kernel.mailbox.trySubmit(.play(generation: kernel.mailbox.transportGeneration))
            var left = [Float](repeating: 0, count: 512), right = left
            for _ in 0..<4 { kernel.render(frameCount: 512, left: &left, right: &right) }
            _ = kernel.mailbox.trySubmit(.init(kind: 1, parameter: ParameterID.s1PcfOn.rawValue, value: 1))
            _ = kernel.mailbox.trySubmit(.init(kind: 4, value: 1, integer: 36, generation: kernel.mailbox.transportGeneration))
            kernel.render(frameCount: 512, left: &left, right: &right)
            return left
        }
        XCTAssertEqual(try signal(initiallyRouted: false), try signal(initiallyRouted: true))
    }

    func testExtraMutedPCFSourceCannotChangeAudibleSignal() throws {
        let samples = try RenderKernelTests.samples()
        for backend in SoundEngineBackend.allCases {
            func render(extraRoute: Bool) throws -> [Float] {
                let kernel = RenderKernel(backend: backend)
                try kernel.prepare(configuration: .init(sampleRate: 48000, maxFrames: 512), samples: samples)
                for (id, value) in [(ParameterID.fxPcfOn, Float(1)), (.fxPcfFreq, 0.2), (.fxPcfAmt, 0.8), (.s1PcfOn, 1), (.s2IsMixOn, 0), (.s2PcfOn, extraRoute ? 1 : 0)] {
                    _ = kernel.mailbox.trySubmit(.init(kind: 1, parameter: id.rawValue, value: value))
                }
                var rack = RackPatternSnapshot(), pattern = FixedPattern()
                pattern.setStep(0, midiNote: 36, accent: true, slide: false, rest: false)
                rack.setPattern(pattern, unit: .tb303One, id: PatternID(bank: 0, slot: 0)!)
                rack.setPattern(pattern, unit: .tb303Two, id: PatternID(bank: 0, slot: 0)!)
                _ = kernel.mailbox.publishPatternSnapshot(rack)
                _ = kernel.mailbox.trySubmit(.play(generation: kernel.mailbox.transportGeneration))
                var result: [Float] = [], left = [Float](repeating: 0, count: 512), right = left
                for _ in 0..<8 {
                    kernel.render(frameCount: 512, left: &left, right: &right)
                    XCTAssertTrue(left.allSatisfy(\.isFinite)); result += left
                }
                return result
            }
            let single = try render(extraRoute: false)
            XCTAssertGreaterThan(single.map(abs).max() ?? 0, 0)
            XCTAssertEqual(try render(extraRoute: true), single, "\(backend)")
        }
    }
}
