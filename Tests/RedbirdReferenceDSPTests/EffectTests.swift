import XCTest
@testable import RedbirdReferenceDSP
final class EffectTests: XCTestCase {
    func testOriginalDistortionTableLandmarksAndOddSymmetry() {
        let d = OriginalDistortion()
        XCTAssertEqual(d.tableSample(shape: 0, index: 128), 0)
        // Independently calculate a landmark from the original init's constants/instructions.
        let j = 64.0, ramp = j/128
        let expected = Float(0.7 * (sin(j * Double(Float(0.0030679591))) * 256 * (1-ramp) + ramp*ramp*256))
        XCTAssertEqual(d.tableSample(shape: 0, index: 192), expected, accuracy: 0.0001)
        XCTAssertEqual(d.tableSample(shape: 0, index: 64), -expected, accuracy: 0.0001)
        XCTAssertNotEqual(d.process(0.6, amount: 0.8, shape: 0), d.process(0.6, amount: 0.8, shape: 1))
        XCTAssertTrue(d.process(.greatestFiniteMagnitude, amount: 1, shape: 1).isFinite)
    }
    func testDistortionZeroAmountAndSmallAmountPreserveDrySignal() {
        let distortion = OriginalDistortion()
        for shape: Float in [0, 0.5, 1] {
            for input: Float in [-0.8, -0.2, 0.2, 0.8] {
                XCTAssertEqual(distortion.process(input, amount: 0, shape: shape), input)
                XCTAssertEqual(distortion.process(input, amount: 0.001, shape: shape), input, accuracy: 0.002)
            }
        }
    }
    func testWarmDistortionKeepsStereoIndependentAndDiscardsBypassedOrResetTail() {
        let table = OriginalDistortion()
        var effect = WarmDistortion(sampleRate: 48000)
        let impulse = effect.process(left: 0.4, right: 0, enabled: true, amount: 1, shape: 0.5, table: table)
        XCTAssertGreaterThan(impulse.0, 0)
        XCTAssertEqual(impulse.1, 0)
        let dry = effect.process(left: 0.2, right: -0.1, enabled: false, amount: 1, shape: 0.5, table: table)
        XCTAssertEqual(dry.0, 0.2); XCTAssertEqual(dry.1, -0.1)
        let afterBypass = effect.process(left: 0, right: 0, enabled: true, amount: 1, shape: 0.5, table: table)
        XCTAssertEqual(afterBypass.0, 0); XCTAssertEqual(afterBypass.1, 0)
        _ = effect.process(left: 0.4, right: -0.2, enabled: true, amount: 1, shape: 0.5, table: table)
        effect.reset()
        let afterReset = effect.process(left: 0, right: 0, enabled: true, amount: 1, shape: 0.5, table: table)
        XCTAssertEqual(afterReset.0, 0); XCTAssertEqual(afterReset.1, 0)
    }
    func testWarmDistortionAttenuatesUpperBandAcrossSampleRates() {
        let table = OriginalDistortion()
        for rate in [22050.0, 44100, 48000, 96000, 192000] {
            func energy(_ frequency: Double) -> Double {
                var effect = WarmDistortion(sampleRate: rate), sum = 0.0
                for i in 0..<4096 {
                    let input = Float(sin(2 * Double.pi * frequency * Double(i) / rate)) * 0.01
                    let output = effect.process(left: input, right: 0, enabled: true, amount: 1, shape: 0.5, table: table)
                    if i >= 1024 { sum += Double(output.0) * Double(output.0) }
                }
                return sum
            }
            let upper = min(12000, rate * 0.4)
            XCTAssertLessThan(energy(upper) / energy(1000), 0.65, "rate \(rate)")
        }
    }
    func testPCFCutoffJumpDoesNotDumpStoredResonanceIntoOneSample() {
        // Measured unsmoothed baseline for this exact input and cutoff step.
        // Require at least 80% less peak sample discontinuity, not reduced Q.
        for (rate, unsmoothedJump): (Double, Float) in [(44100, 1.1699301), (48000, 1.1699779), (96000, 0.8488532)] {
            var filter = PatternFilter(sampleRate: rate)
            var previous: Float = 0
            var maximumJump: Float = 0
            for i in 0..<Int(rate * 0.55) {
                let cutoff: Float = i < Int(rate * 0.4) ? 0 : 1
                let input = Float(sin(2 * Double.pi * 60 * Double(i) / rate)) * 0.1
                let output = filter.process(input, cutoff: cutoff, q: 1, bandpass: false)
                if i > Int(rate * 0.39) { maximumJump = max(maximumJump, abs(output - previous)) }
                XCTAssertTrue(output.isFinite)
                previous = output
            }
            XCTAssertLessThan(maximumJump, unsmoothedJump * 0.2, "Cutoff jumps must not turn stored low-frequency resonance into a broadband impulse at \(rate) Hz")
        }
    }

    func testPCFCutoffAutomationIsBoundedInBothModesAndDirections() {
        for rate in [44100.0, 48000, 96000] {
            for bandpass in [false, true] {
                for upward in [false, true] {
                    var filter = PatternFilter(sampleRate: rate)
                    var previous: Float = 0, jump: Float = 0
                    for frame in 0..<Int(rate * 0.55) {
                        let low = frame < Int(rate * 0.4) ? upward : !upward
                        let output = filter.process(Float(sin(2 * Double.pi * 60 * Double(frame) / rate)) * 0.1,
                                                    cutoff: low ? 0 : 1, q: 1, bandpass: bandpass)
                        XCTAssertTrue(output.isFinite)
                        if frame >= Int(rate * 0.39) { jump = max(jump, abs(output - previous)) }
                        previous = output
                    }
                    XCTAssertLessThan(jump, 0.25, "rate=\(rate), BP=\(bandpass), upward=\(upward)")
                }
            }
        }
    }

    func testPCFSmoothingPreservesSteadyResonanceAndResetStartsAtRequestedCutoff() {
        for rate in [44100.0, 48000, 96000] {
            let hz = 440.0
            let cutoff = Float(log(hz / 60) / log(200))
            let q: Float = 0.75
            var filter = PatternFilter(sampleRate: rate)
            var squares = 0.0
            var count = 0
            for frame in 0..<Int(rate) {
                let input = Float(sin(2 * Double.pi * hz * Double(frame) / rate)) * 0.02
                let output = filter.process(input, cutoff: cutoff, q: q, bandpass: false)
                if frame >= Int(rate / 2) { squares += Double(output) * Double(output); count += 1 }
            }
            // At cutoff, the TPT lowpass gain is Q = 1 / damping.
            let expectedGain = 0.707 + Double(q) * 12
            XCTAssertEqual(sqrt(squares / Double(count)) / (0.02 / sqrt(2)), expectedGain, accuracy: 0.01)
            filter.reset()
            var fresh = PatternFilter(sampleRate: rate)
            for _ in 0..<100 {
                XCTAssertEqual(filter.process(0.1, cutoff: 0.8, q: q, bandpass: false),
                               fresh.process(0.1, cutoff: 0.8, q: q, bandpass: false))
            }
        }
    }

    func testPCFUsesOriginalVariableLengthsAndEncodedCells() {
        XCTAssertEqual(OriginalPCFPatterns.periods.count, 55)
        XCTAssertTrue(OriginalPCFPatterns.periods.contains { $0 != 16 })
        XCTAssertEqual(OriginalPCFPatterns.cell(pattern: 0, step: 0), 120)
        XCTAssertEqual(OriginalPCFPatterns.cell(pattern: 0, step: 16), 120)
        XCTAssertEqual(OriginalPCFPatterns.cell(pattern: -1, step: 0), 0)
        XCTAssertEqual(OriginalPCFPatterns.cell(pattern: 0, step: -1), 0)
    }
    func testPCFRepeatsEachOriginalPeriodPastThirtyTwoSteps() {
        for pattern in 0..<55 {
            let period = Int(OriginalPCFPatterns.periods[pattern])
            // One sample per PCF cell makes boundaries directly observable.
            let rate = Double(OriginalPCFPatterns.grids[pattern]) / 2
            var envelope = PCFEnvelope()
            var cycle: [Float] = []
            for step in 0..<(period * 4) {
                let value = envelope.advance(pattern: pattern, tempo: 120, decay: 0, sampleRate: rate)
                cycle.append(value)
                if step >= period * 2 { XCTAssertEqual(value, cycle[step-period], accuracy: 0.00001, "pattern \(pattern), step \(step)") }
            }
        }
    }
    func testDelayTimingFeedbackAndReset() {
        let d = TempoDelay(sampleRate: 48000)
        var first = -1
        for i in 0..<13000 {
            let y = d.process(left: i == 0 ? 1 : 0, right: 0, frames: 6000, feedback: 0.5, pan: 0.5)
            if abs(y.0) > 0.001 && first < 0 { first=i }
            if i == 12000 { XCTAssertEqual(y.0, 0.5, accuracy: 0.0001) }
        }
        XCTAssertEqual(first, 6000)
        d.reset()
        XCTAssertEqual(d.process(left: 0, right: 0, frames: 6000, feedback: 0.9, pan: 0.5).0, 0)
    }
    func testCompressorAndLinkedOutputGuardRemainFiniteAndRespectCeiling() {
        var comp = StereoCompressor(sampleRate: 44100)
        var guardState = OutputGuard(sampleRate: 44100)
        for i in 0..<10000 {
            let output = comp.process(left: 2, right: 1, threshold: 0.8, ratio: 1)
            let safe = guardState.process(left: output.0, right: output.1)
            XCTAssertTrue(safe.0.isFinite); XCTAssertLessThanOrEqual(abs(safe.0), OutputGuard.ceiling)
            XCTAssertEqual(safe.0, safe.1*2, accuracy: 0.00001)
            if i == 9999 { XCTAssertLessThan(output.0, 0.5) }
        }
        XCTAssertEqual(guardState.process(left: .nan, right: .infinity).0, 0)
    }
    func testPCFFilterSurvivesImpulseExtremeResonanceAndSampleRates() {
        for rate in [44100.0,48000.0,192000.0] {
            var f = PatternFilter(sampleRate: rate)
            var peak: Float = 0
            for i in 0..<20000 {
                let y = f.process(i == 0 ? 1 : 0, cutoff: 0.99, q: 1, bandpass: false)
                XCTAssertTrue(y.isFinite); peak=max(peak,abs(y))
            }
            XCTAssertGreaterThan(peak, 0.001); XCTAssertLessThan(peak, 5)
        }
    }
}
