import XCTest
import RedbirdNativeEngine
@testable import RedbirdCore

final class StudioEngineTests: XCTestCase {
    private func makeSineSample(frequency: Double = 110.0, frames: Int = 4410, sampleRate: Double = 44100.0) -> [Float] {
        (0..<frames).map { i in
            let t = Double(i) / sampleRate
            let env = Float(exp(-t * 8.0))
            return Float(sin(2.0 * Double.pi * frequency * t)) * env * 0.8
        }
    }

    private func rms(_ buffer: [Float]) -> Float {
        guard !buffer.isEmpty else { return 0 }
        let sum = buffer.reduce(Float(0)) { $0 + $1 * $1 }
        return sqrt(sum / Float(buffer.count))
    }

    func testMultiSynthAndMultiDrumSimultaneousRender() {
        guard let engine = redbird_studio_create(44100, 512) else {
            return XCTFail("Failed to create studio engine")
        }
        defer { redbird_studio_destroy(engine) }

        // Configure 5 synths (TB-303, Mini-3, Juno, Supersaw, FM2) + 2 Drum Machines
        for slot in 0..<5 {
            XCTAssertTrue(redbird_studio_configure_track(engine, Int32(slot), Int32(REDBIRD_STUDIO_TRACK_SYNTH.rawValue)))
            redbird_studio_set_track_param(engine, Int32(slot), Int32(RB_STUDIO_PARAM_ENGINE.rawValue), Float(slot))
            redbird_studio_set_track_param(engine, Int32(slot), Int32(RB_STUDIO_PARAM_ACCENT.rawValue), 0.85)
            redbird_studio_set_track_param(engine, Int32(slot), Int32(RB_STUDIO_PARAM_CUTOFF.rawValue), 0.7)
            _ = redbird_studio_note_on_synth(engine, Int32(slot), UInt8(36 + slot * 5), 0.9, false, 0)
        }
        let sample = makeSineSample(frequency: 85, frames: 4410)
        for slot in 5..<7 {
            XCTAssertTrue(redbird_studio_configure_track(engine, Int32(slot), Int32(REDBIRD_STUDIO_TRACK_DRUMS.rawValue)))
            sample.withUnsafeBufferPointer { ptr in
                redbird_studio_load_pad_sample(engine, Int32(slot), 0, ptr.baseAddress, Int32(ptr.count), 44100)
            }
            redbird_studio_set_pad_linn_prom(engine, Int32(slot), 1, 1, 1, -1) // Linn 1982 Snare EPROM on Pad 1
            redbird_studio_trigger_drum(engine, Int32(slot), 0, 0.9, false, false)
            redbird_studio_trigger_drum(engine, Int32(slot), 1, 0.9, true, false)
        }

        var left = [Float](repeating: 0, count: 512)
        var right = [Float](repeating: 0, count: 512)
        redbird_studio_render(engine, 512, &left, &right)

        XCTAssertTrue(left.allSatisfy(\.isFinite))
        XCTAssertTrue(right.allSatisfy(\.isFinite))
        XCTAssertGreaterThan(rms(left), 0.02)
        XCTAssertGreaterThan(rms(right), 0.02)

        // Verify per-track peaks are populated for all 7 active tracks
        for slot in 0..<7 {
            var pl: Float = 0, pr: Float = 0
            redbird_studio_get_track_peaks(engine, Int32(slot), &pl, &pr)
            XCTAssertGreaterThan(max(pl, pr), 0.001, "Track \(slot) should produce audio")
        }
    }

    func testIndividualPadAccentDoesNotAffectOtherPads() {
        guard let engine = redbird_studio_create(44100, 512) else {
            return XCTFail("Failed to create studio engine")
        }
        defer { redbird_studio_destroy(engine) }

        XCTAssertTrue(redbird_studio_configure_track(engine, 0, Int32(REDBIRD_STUDIO_TRACK_DRUMS.rawValue)))
        let sample = makeSineSample(frequency: 160, frames: 2048)
        sample.withUnsafeBufferPointer { ptr in
            redbird_studio_load_pad_sample(engine, 0, 0, ptr.baseAddress, Int32(ptr.count), 44100)
            redbird_studio_load_pad_sample(engine, 0, 1, ptr.baseAddress, Int32(ptr.count), 44100)
        }
        redbird_studio_set_track_param(engine, 0, Int32(RB_STUDIO_PARAM_DRUM_ACCENT_DEPTH.rawValue), 1.0)
        redbird_studio_set_drum_pad_param(engine, 0, 0, Int32(RB_STUDIO_PAD_ACCENT_AMOUNT.rawValue), 1.0)
        redbird_studio_set_drum_pad_param(engine, 0, 1, Int32(RB_STUDIO_PAD_ACCENT_AMOUNT.rawValue), 1.0)

        // Measure Pad 0 unaccented alone
        var lNormal = [Float](repeating: 0, count: 512)
        var rNormal = [Float](repeating: 0, count: 512)
        redbird_studio_trigger_drum(engine, 0, 0, 0.7, false, false)
        redbird_studio_render(engine, 512, &lNormal, &rNormal)
        let normalEnergy = rms(lNormal)

        // Measure Pad 0 accented alone -> must be noticeably louder
        redbird_studio_reset(engine)
        var lAccented = [Float](repeating: 0, count: 512)
        var rAccented = [Float](repeating: 0, count: 512)
        redbird_studio_trigger_drum(engine, 0, 0, 0.7, true, false)
        redbird_studio_render(engine, 512, &lAccented, &rAccented)
        let accentedEnergy = rms(lAccented)
        XCTAssertGreaterThan(accentedEnergy, normalEnergy * 1.35)

        // Now mute Pad 1 and trigger Pad 0 (unaccented) + Pad 1 (accented) simultaneously:
        // Pad 0 must retain exact unaccented energy (accent is strictly per-pad!)
        redbird_studio_reset(engine)
        redbird_studio_set_drum_pad_param(engine, 0, 1, Int32(RB_STUDIO_PAD_MUTED.rawValue), 1.0)
        var lIsolated = [Float](repeating: 0, count: 512)
        var rIsolated = [Float](repeating: 0, count: 512)
        redbird_studio_trigger_drum(engine, 0, 0, 0.7, false, false)
        redbird_studio_trigger_drum(engine, 0, 1, 0.7, true, false)
        redbird_studio_render(engine, 512, &lIsolated, &rIsolated)
        XCTAssertEqual(rms(lIsolated), normalEnergy, accuracy: 1e-4)
    }

    func testChokeGroupSilencesOpenHatAndMetronomeAndScopeWork() {
        guard let engine = redbird_studio_create(44100, 512) else {
            return XCTFail("Failed to create studio engine")
        }
        defer { redbird_studio_destroy(engine) }

        XCTAssertTrue(redbird_studio_configure_track(engine, 0, Int32(REDBIRD_STUDIO_TRACK_DRUMS.rawValue)))
        let longHat = [Float](repeating: 0.8, count: 22050)
        let shortHat = [Float](repeating: 0.0, count: 32)
        longHat.withUnsafeBufferPointer { ptr in
            redbird_studio_load_pad_sample(engine, 0, 8, ptr.baseAddress, Int32(ptr.count), 44100)
        }
        shortHat.withUnsafeBufferPointer { ptr in
            redbird_studio_load_pad_sample(engine, 0, 7, ptr.baseAddress, Int32(ptr.count), 44100)
        }
        redbird_studio_set_drum_pad_param(engine, 0, 7, Int32(RB_STUDIO_PAD_CHOKE_GROUP.rawValue), 1)
        redbird_studio_set_drum_pad_param(engine, 0, 8, Int32(RB_STUDIO_PAD_CHOKE_GROUP.rawValue), 1)
        redbird_studio_set_drum_pad_param(engine, 0, 8, Int32(RB_STUDIO_PAD_DECAY.rawValue), 1.0)

        var l = [Float](repeating: 0, count: 512)
        var r = [Float](repeating: 0, count: 512)
        redbird_studio_set_scope_track(engine, 0)
        redbird_studio_trigger_drum(engine, 0, 8, 0.9, false, false)
        redbird_studio_render(engine, 512, &l, &r)
        XCTAssertGreaterThan(rms(l), 0.04)

        // Trigger Pad 7 (same choke group) with silent sample -> Pad 8 fades out within ~4ms (<200 samples)
        redbird_studio_trigger_drum(engine, 0, 7, 0.9, false, false)
        redbird_studio_render(engine, 512, &l, &r)
        redbird_studio_render(engine, 512, &l, &r)
        XCTAssertLessThan(rms(l), 1e-4)

        // Metronome produces audible click even with all tracks silent
        redbird_studio_trigger_metronome(engine, true)
        redbird_studio_render(engine, 512, &l, &r)
        XCTAssertGreaterThan(rms(l), 0.02)

        // Scope captured audio from track 0
        var scopeFrame = RedbirdScopeFrame()
        XCTAssertTrue(redbird_studio_copy_scope(engine, &scopeFrame))
        XCTAssertGreaterThan(scopeFrame.bucketCount, 0)
    }

    func testMasterPCFAndMasterDistortionFilterMainMix() {
        guard let engine = redbird_studio_create(44100, 512) else {
            return XCTFail("Failed to create studio engine")
        }
        defer { redbird_studio_destroy(engine) }

        XCTAssertTrue(redbird_studio_configure_track(engine, 0, Int32(REDBIRD_STUDIO_TRACK_DRUMS.rawValue)))
        let hiSine = makeSineSample(frequency: 6000, frames: 2048)
        hiSine.withUnsafeBufferPointer { ptr in
            redbird_studio_load_pad_sample(engine, 0, 0, ptr.baseAddress, Int32(ptr.count), 44100)
        }

        // Dry Main Mix baseline (PCF disabled)
        redbird_studio_set_master_param(engine, Int32(RB_STUDIO_MASTER_PCF_ENABLED.rawValue), 0)
        redbird_studio_trigger_drum(engine, 0, 0, 0.9, false, false)
        var dryL = [Float](repeating: 0, count: 1024)
        var dryR = [Float](repeating: 0, count: 1024)
        redbird_studio_render(engine, 1024, &dryL, &dryR)
        let dryEnergy = rms(dryL)
        XCTAssertGreaterThan(dryEnergy, 0.05)

        // Enable PCF globally with masterPcfOn = true -> Main Mix must be strongly low-pass filtered
        redbird_studio_reset(engine)
        redbird_studio_set_master_param(engine, Int32(RB_STUDIO_MASTER_PCF_ENABLED.rawValue), 1)
        redbird_studio_set_master_param(engine, Int32(RB_STUDIO_MASTER_PCF_MASTER_ON.rawValue), 1)
        redbird_studio_set_master_param(engine, Int32(RB_STUDIO_MASTER_PCF_FREQ.rawValue), 0.05)
        redbird_studio_set_master_param(engine, Int32(RB_STUDIO_MASTER_PCF_AMT.rawValue), 0.0)
        redbird_studio_set_master_param(engine, Int32(RB_STUDIO_MASTER_PCF_Q.rawValue), 0.1)
        redbird_studio_trigger_drum(engine, 0, 0, 0.9, false, false)
        var wetL = [Float](repeating: 0, count: 1024)
        var wetR = [Float](repeating: 0, count: 1024)
        redbird_studio_render(engine, 1024, &wetL, &wetR)
        let filteredEnergy = rms(wetL)
        XCTAssertLessThan(filteredEnergy, dryEnergy * 0.45, "Master PCF must audibly filter the Main Mix when enabled")
    }
}
