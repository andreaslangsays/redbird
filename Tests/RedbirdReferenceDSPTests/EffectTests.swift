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
