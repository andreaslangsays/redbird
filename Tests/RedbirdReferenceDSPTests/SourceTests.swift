import XCTest
@testable import RedbirdReferenceDSP
final class TestSampleOwner {
    let data: UnsafeMutablePointer<Float>
    let count: Int
    init(count: Int = 1024) {
        self.count = count; data = .allocate(capacity: count)
        data.initialize(repeating: 0, count: count)
        for i in 0..<count { data[i] = Float(sin(Double(i) * 0.1)) * 0.4 }
    }
    deinit { data.deinitialize(count: count); data.deallocate() }
    func bank() throws -> SampleBank {
        try SampleBank(samples: Array(repeating: SampleView(pointer: UnsafePointer(data), count: count, sampleRate: 44100), count: 46), owner: self)
    }
}
final class SourceTests: XCTestCase {
    func testOverlappingDrumsChokeAndResetPreserveBaselineSamples() throws {
        for unit: UInt8 in [2,3] {
            for rate in [44100.0,48000.0] {
                let drums = DrumMachine(unit:unit,sampleRate:rate,samples:try TestSampleOwner(count:257).bank())
                var hash: UInt64 = 14695981039346656037
                for frame in 0..<4096 {
                    if frame%17 == 0 { drums.trigger(instrument:1+(frame/17)%11,velocity:0.8,tune:0.7,decay:0.6,tone:0.5,snappy:0.4) }
                    if frame == 2300 { drums.chokeHiHats() }
                    if frame == 3000 { drums.reset() }
                    let sample = drums.render()
                    hash = (hash ^ UInt64(sample.bitPattern)) &* 1099511628211
                    XCTAssertLessThanOrEqual(drums.activeVoiceCount,24)
                }
                print("POOL_BASELINE unit=\(unit) rate=\(rate) hash=\(hash)")
                let expected: [UInt64] = [12731010614632119693,6265571908248281961,5521106319882812081,5914514882183624806]
                XCTAssertEqual(hash, expected[Int(unit-2)*2+(rate == 44100 ? 0 : 1)])
                for _ in 0..<2048 { _ = drums.render() }
                XCTAssertEqual(drums.activeVoiceCount,0)
            }
        }
    }
    func testBassHasFiniteOutputCorrectPitchAndReset() {
        var bass = BassVoice(sampleRate: 48000)
        bass.noteOn(note: 45, velocity: 1, accent: false, slide: false)
        var phaseCycles = 0; var previous = bass.phase
        var peak: Float = 0
        for _ in 0..<48000 {
            let s = bass.render(cutoff: 0.5, resonance: 0.8, envMod: 0.5, decay: 0.5, accentAmount: 0.5, waveform: false, tune: 0.5)
            XCTAssertTrue(s.isFinite); peak = max(peak, abs(s))
            if bass.phase < previous { phaseCycles += 1 }; previous = bass.phase
        }
        XCTAssertEqual(phaseCycles, 110, accuracy: 1); XCTAssertGreaterThan(peak, 0.001)
        bass.reset(); XCTAssertEqual(bass.render(cutoff: 0.5, resonance: 1, envMod: 1, decay: 1, accentAmount: 1, waveform: true, tune: 0.5), 0)
    }
    func testSilentSlideStepPreparesPitchForFollowingNormalNote() {
        var bass = BassVoice(sampleRate: 48000)
        bass.noteOn(note: 36, velocity: 1, accent: false, slide: false)
        _ = bass.render(cutoff: 0.5, resonance: 0.5, envMod: 0.5, decay: 0.5, accentAmount: 0.5, waveform: false, tune: 0.5)
        bass.pauseWithSlide(note: 40)
        for _ in 0..<100 { XCTAssertEqual(bass.render(cutoff: 0.5, resonance: 0.5, envMod: 0.5, decay: 0.5, accentAmount: 0.5, waveform: false, tune: 0.5), 0) }
        bass.noteOn(note: 43, velocity: 1, accent: false, slide: false)
        XCTAssertEqual(bass.envelope, 1)
        let before = bass.phase
        _ = bass.render(cutoff: 0.5, resonance: 0.5, envMod: 0.5, decay: 0.5, accentAmount: 0.5, waveform: false, tune: 0.5)
        let frequency = (bass.phase-before)*48000
        XCTAssertGreaterThan(frequency, 440 * pow(2, (40.0-69)/12))
        XCTAssertLessThan(frequency, 440 * pow(2, (41.0-69)/12))
        bass.noteOff(); bass.noteOn(note: 48, velocity: 1, accent: false, slide: false)
        XCTAssertEqual(bass.envelope, 1)
    }
    func testSlideAfterReleasedGateRetriggersAudibleEnvelope() {
        var bass = BassVoice(sampleRate: 48000)
        bass.noteOn(note: 36, velocity: 1, accent: false, slide: false)
        for frame in 0..<6000 {
            if frame == 3600 { bass.noteOff() }
            _ = bass.render(cutoff: 0.5, resonance: 0.5, envMod: 0.5, decay: 0.5, accentAmount: 0.5, waveform: false, tune: 0.5)
        }
        bass.noteOn(note: 43, velocity: 1, accent: false, slide: true)
        XCTAssertEqual(bass.envelope, 1)
    }
    func testSlideRetainsEnvelopeAndIgnoresUnrelatedNoteOff() {
        var bass = BassVoice(sampleRate: 44100)
        bass.noteOn(note: 36, velocity: 1, accent: false, slide: false)
        _ = bass.render(cutoff: 0.5, resonance: 0.5, envMod: 0.5, decay: 0.5, accentAmount: 0.5, waveform: false, tune: 0.5)
        let env = bass.envelope
        bass.noteOn(note: 48, velocity: 1, accent: false, slide: true)
        XCTAssertEqual(bass.envelope, env)
        bass.noteOff(note: 36); XCTAssertTrue(bass.gated)
        bass.noteOff(note: 48); XCTAssertFalse(bass.gated)
    }
    func testSamplePlayerUsesSourceRateAndEveryDrumProducesOutput() throws {
        let owner = TestSampleOwner(); let bank = try owner.bank()
        for unit: UInt8 in [2,3] {
            let drums = DrumMachine(unit: unit, sampleRate: 48000, samples: bank)
            for instrument in 1...11 {
                drums.reset(); drums.trigger(instrument: instrument, velocity: 1, tune: 0.5, decay: 0.5, tone: 1)
                var peak: Float = 0; var activeFrames = 0
                while drums.activeVoiceCount > 0 && activeFrames < 2000 { peak = max(peak, abs(drums.render())); activeFrames += 1 }
                XCTAssertGreaterThan(peak, 0.01, "instrument \(instrument)")
                XCTAssertEqual(activeFrames, Int(ceil(Double(owner.count) * 48000 / 44100)), accuracy: 2)
            }
        }
    }
    func testHiHatChokeResetAndVoicePoolStayBounded() throws {
        let drums = DrumMachine(unit: 2, sampleRate: 44100, samples: try TestSampleOwner().bank())
        drums.trigger(instrument: 10, velocity: 1, tune: 0.5, decay: 1, tone: 1)
        XCTAssertEqual(drums.activeVoiceCount, 1)
        drums.trigger(instrument: 11, velocity: 1, tune: 0.5, decay: 1, tone: 1)
        for _ in 0..<256 { _ = drums.render() }
        XCTAssertEqual(drums.activeVoiceCount, 1)
        for _ in 0..<1000 { drums.trigger(instrument: 1, velocity: 1, tune: 0.5, decay: 1, tone: 1) }
        XCTAssertLessThanOrEqual(drums.activeVoiceCount, 24)
        drums.reset(); XCTAssertEqual(drums.activeVoiceCount, 0); XCTAssertEqual(drums.render(), 0)
    }
}
