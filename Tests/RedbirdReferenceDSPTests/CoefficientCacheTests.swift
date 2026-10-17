import XCTest
@testable import RedbirdReferenceDSP

final class CoefficientCacheTests: XCTestCase {
    func testCompressorCachesOnlyControlCoefficientsAndMatchesUncachedCurve() {
        let rate = 48000.0
        var compressor = StereoCompressor(sampleRate: rate)
        var envelope: Float = 0
        let attack = Float(exp(-1/(rate*0.003))), release = Float(exp(-1/(rate*0.12)))
        for frame in 0..<12000 {
            if frame == 6000 { compressor.reset(); envelope = 0 }
            let threshold: Float = frame < 4000 ? 0.7 : 0.3
            let ratio: Float = frame < 8000 ? 0.8 : 0.2
            let left = Float(sin(Double(frame)*0.013))*1.5, right = left*0.25
            let peak = max(abs(left),abs(right)), c = peak > envelope ? attack : release
            envelope = peak+c*(envelope-peak)
            let t = pow(Float(10),(-6-30*threshold)/20), r = 1+ratio*19
            let gain: Float = envelope>t ? pow(t/max(envelope,0.000001),1-1/r) : 1
            let result = compressor.process(left:left,right:right,threshold:threshold,ratio:ratio)
            XCTAssertEqual(result.0, left*gain); XCTAssertEqual(result.1, right*gain)
        }
        XCTAssertEqual(compressor.coefficientUpdateCount, 3)
    }
    func testBassReusesStaticCutoffButRespondsToControlChanges() {
        var voice = BassVoice(sampleRate: 48000)
        voice.noteOn(note: 48, velocity: 1, accent: false, slide: false)
        for _ in 0..<4096 { _ = voice.render(cutoff:0.5,resonance:0.5,envMod:0.5,decay:0.5,accentAmount:0.5,waveform:false,tune:0.5) }
        XCTAssertEqual(voice.cutoffCoefficientUpdateCount, 1)
        for _ in 0..<16 { _ = voice.render(cutoff:0.7,resonance:0.5,envMod:0.5,decay:0.5,accentAmount:0.5,waveform:false,tune:0.5) }
        XCTAssertEqual(voice.cutoffCoefficientUpdateCount, 2)
    }
}
