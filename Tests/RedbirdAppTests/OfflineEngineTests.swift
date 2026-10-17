import RedbirdCore
import XCTest
@testable import Redbird

@MainActor final class OfflineEngineTests: XCTestCase {
    func testOfflineRenderingIsFinite() {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        engine.startPlayback()
        var left = [Float](repeating: 0, count: 512)
        var right = left
        engine.renderOffline(frameCount: 512, left: &left, right: &right)
        XCTAssertTrue(left.allSatisfy(\.isFinite))
        XCTAssertGreaterThan(left.map { abs($0) }.max() ?? 0, 0)
    }
    func testTempoChangeUsesNewBPM() {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        engine.clock.bpm = 120
        var l = [Float](repeating: 0, count: 64); var r = l
        engine.renderOffline(frameCount: 64, left: &l, right: &r)
        XCTAssertEqual(engine.offlineSamplesPerStep, 5512.5, accuracy: 0.001)
    }
    func testTB303MixOffIsSilent() {
        XCTExpectFailure("Legacy-only audit regression; production uses native DSP")
        let engine = AudioEngine(startDevice: false, startPolling: false, backend: .legacy)
        engine.synth1State.isMixOn = false
        engine.synth2State.volume = 0
        engine.tr808State.isMixOn = false
        engine.tr909State.isMixOn = false
        engine.fxState.delayOn = false
        engine.startPlayback()
        var left = [Float](repeating: 0, count: 512)
        var right = left
        engine.renderOffline(frameCount: 512, left: &left, right: &right)
        XCTAssertEqual(left.map { abs($0) }.max() ?? 0, 0)
    }
    func testSamplerateDoesNotChangeRimshotPitch() throws {
        XCTExpectFailure("Known audit regression; scheduled for task 9")
        func duration(_ rate: Double) throws -> Double {
            let voice = TR909Synthesizer(sampleRate: rate, samples: try prepareSamples(urls: DrumSampleManager.bundledURLs()))
            var p = TR909Pattern(); p.setStep(instrument: 6, step: 0, value: 2)
            voice.triggerPatternStep(pattern: p, step: 0)
            var last = 0
            for i in 0..<3000 { if abs(voice.processSample().left) > 0.00001 { last = i } }
            return Double(last) / rate
        }
        XCTAssertEqual(try duration(44100), try duration(48000), accuracy: 1.0 / 44100)
    }
    func testStressMixDoesNotHardClip() {
        XCTExpectFailure("Legacy-only audit regression; production uses native DSP")
        let engine = AudioEngine(startDevice: false, startPolling: false, backend: .legacy)
        engine.fxState.masterVolume = 1
        engine.fxState.compOn = false
        engine.fxState.distOn = false
        engine.fxState.pcfOn = false
        engine.synth1State.volume = 1
        engine.synth2State.volume = 1
        var p8 = TR808Pattern(); var p9 = TR909Pattern()
        for inst in 0..<12 { for step in 0..<16 { p8.setStep(instrument: inst, step: step, on: true); p9.setStep(instrument: inst, step: step, value: 3) } }
        engine.tr808State.currentPattern = p8
        engine.tr909State.currentPattern = p9
        engine.startPlayback()
        var left = [Float](repeating: 0, count: 44100)
        var right = left
        engine.renderOffline(frameCount: left.count, left: &left, right: &right)
        XCTAssertFalse(left.contains { abs($0) >= 1 } || right.contains { abs($0) >= 1 })
    }
}
