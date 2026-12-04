import XCTest
import RedbirdNativeEngine
@testable import RedbirdCore

final class SignalFlowAndLiveKitSwapTests: XCTestCase {
    private func renderDrumBlock(
        unit: Int,
        linnMode: Int = 0,
        mixerEnabled: Bool = true,
        fxPcfOn: Bool = false,
        unitPcfOn: Bool = false,
        fxDistOn: Bool = false,
        unitDistOn: Bool = false,
        fxCompOn: Bool = false,
        unitCompOn: Bool = false,
        fxDelayOn: Bool = false,
        delaySend: Float = 0,
        frames: Int = 4096
    ) throws -> ([Float], [Float]) {
        let e = try XCTUnwrap(redbird_engine_create(48000, 512))
        defer { redbird_engine_destroy(e) }
        // Rich harmonic impulse + decay sample so LP/BP PCF, Distortion, and Comp are clearly measurable.
        let sample: [Float] = (0..<4096).map { i in
            let t = Double(i) / 48000.0
            let env = exp(-t * 10.0)
            return Float((sin(2 * .pi * 120 * t) * 0.45 + sin(2 * .pi * 2400 * t) * 0.35 + sin(2 * .pi * 6000 * t) * 0.20) * env)
        }
        redbird_engine_load_sample(e, 1000, sample, Int32(sample.count), 48000)
        redbird_engine_load_sample(e, 1025, sample, Int32(sample.count), 48000)
        redbird_engine_load_sample(e, 1026, sample, Int32(sample.count), 48000)
        redbird_engine_load_sample(e, 1027, sample, Int32(sample.count), 48000)
        redbird_engine_load_sample(e, 1028, sample, Int32(sample.count), 48000)

        redbird_engine_set_parameter(e, 0x7400, mixerEnabled ? 1 : 0)
        if unit == 3 && linnMode > 0 {
            redbird_engine_set_parameter(e, 0x7500, Float(linnMode))
        }
        redbird_engine_set_parameter(e, 0x5000, 0.85) // master volume
        redbird_engine_set_parameter(e, 0x301b, 0.90) // 808 volume
        redbird_engine_set_parameter(e, 0x401c, 0.90) // 909 volume
        redbird_engine_set_parameter(e, 0x3008, 1.0)  // 808 BD level
        redbird_engine_set_parameter(e, 0x4005, 1.0)  // 909 BD level

        // Global FX parameters
        redbird_engine_set_parameter(e, 0x5002, fxPcfOn ? 1 : 0)
        redbird_engine_set_parameter(e, 0x5005, 0.08) // low cutoff so LP filtering is dramatic
        redbird_engine_set_parameter(e, 0x5006, 0.60)
        redbird_engine_set_parameter(e, 0x5007, 0.0)
        redbird_engine_set_parameter(e, 0x500e, fxDistOn ? 1 : 0)
        redbird_engine_set_parameter(e, 0x500f, 0.75)
        redbird_engine_set_parameter(e, 0x5010, 0.50)
        redbird_engine_set_parameter(e, 0x5011, fxCompOn ? 1 : 0)
        redbird_engine_set_parameter(e, 0x5012, 0.65)
        redbird_engine_set_parameter(e, 0x5013, 0.50) // default 50% threshold!
        redbird_engine_set_parameter(e, 0x5009, fxDelayOn ? 1 : 0)
        redbird_engine_set_parameter(e, 0x500a, 1)    // 1 step
        redbird_engine_set_parameter(e, 0x500c, 0.5)
        redbird_engine_set_parameter(e, 0x6000, 120)

        // Per-channel routing
        let distAddr: UInt32 = unit == 2 ? 0x301f : 0x4020
        let pcfAddr: UInt32 = unit == 2 ? 0x3020 : 0x4021
        let compAddr: UInt32 = unit == 2 ? 0x3021 : 0x4022
        let dlyAddr: UInt32 = unit == 2 ? 0x301d : 0x401e
        redbird_engine_set_parameter(e, distAddr, unitDistOn ? 1 : 0)
        redbird_engine_set_parameter(e, pcfAddr, unitPcfOn ? 1 : 0)
        redbird_engine_set_parameter(e, compAddr, unitCompOn ? 1 : 0)
        redbird_engine_set_parameter(e, dlyAddr, delaySend)
        redbird_engine_settle_offline_controls(e)

        redbird_engine_trigger_drum(e, Int32(unit), 1, 1.0, 0.5, 0.8, 0.8, false, 0.5)
        var l = [Float](repeating: 0, count: frames)
        var r = [Float](repeating: 0, count: frames)
        redbird_engine_render(e, Int32(frames), &l, &r)
        return (l, r)
    }

    private func rms(_ x: [Float]) -> Float {
        guard !x.isEmpty else { return 0 }
        return sqrt(x.reduce(0) { $0 + $1 * $1 } / Float(x.count))
    }

    private func diffRMS(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        return sqrt(zip(a, b).reduce(0) { $0 + ($1.0 - $1.1) * ($1.0 - $1.1) } / Float(a.count))
    }

    func testAllDrumEnginesAudiblyProcessPCFDistortionCompressorAndDelayInChannelMixMode() throws {
        let configs: [(name: String, unit: Int, linnMode: Int)] = [
            ("TR-808", 2, 0),
            ("TR-909", 3, 0),
            ("Linn 1982", 3, 2)
        ]
        for cfg in configs {
            let (dryL, _) = try renderDrumBlock(unit: cfg.unit, linnMode: cfg.linnMode)
            XCTAssertGreaterThan(rms(dryL), 0.02, "\(cfg.name) must produce audible dry signal")

            // PCF: disabled globally or per-channel must match dry; both enabled must dramatically filter!
            let (pcfGlobalOnly, _) = try renderDrumBlock(unit: cfg.unit, linnMode: cfg.linnMode, fxPcfOn: true, unitPcfOn: false)
            XCTAssertEqual(pcfGlobalOnly, dryL, "\(cfg.name): PCF must bypass when channel switch is OFF")

            let (pcfChannelOnly, _) = try renderDrumBlock(unit: cfg.unit, linnMode: cfg.linnMode, fxPcfOn: false, unitPcfOn: true)
            XCTAssertEqual(pcfChannelOnly, dryL, "\(cfg.name): PCF must bypass when global power is OFF")

            let (pcfActive, _) = try renderDrumBlock(unit: cfg.unit, linnMode: cfg.linnMode, fxPcfOn: true, unitPcfOn: true)
            XCTAssertGreaterThan(diffRMS(pcfActive, dryL), 0.015, "\(cfg.name): PCF must audibly filter drum output when active")

            // Distortion
            let (distActive, _) = try renderDrumBlock(unit: cfg.unit, linnMode: cfg.linnMode, fxDistOn: true, unitDistOn: true)
            XCTAssertGreaterThan(diffRMS(distActive, dryL), rms(dryL) * 0.1, "\(cfg.name): Distortion must audibly shape drum output")

            // Compressor at default 50% threshold!
            let (compActive, _) = try renderDrumBlock(unit: cfg.unit, linnMode: cfg.linnMode, fxCompOn: true, unitCompOn: true)
            XCTAssertLessThan(rms(compActive), rms(dryL) * 0.92, "\(cfg.name): Channel compressor must audibly compress at default 50% threshold")

            // Delay (1 step at 120 BPM = 6000 samples at 48 kHz)
            let (noDly, _) = try renderDrumBlock(unit: cfg.unit, linnMode: cfg.linnMode, fxDelayOn: false, delaySend: 0.8, frames: 10000)
            let (withDly, _) = try renderDrumBlock(unit: cfg.unit, linnMode: cfg.linnMode, fxDelayOn: true, delaySend: 0.8, frames: 10000)
            let tailDry = Array(noDly[6000..<9000])
            let tailDly = Array(withDly[6000..<9000])
            XCTAssertGreaterThan(diffRMS(tailDly, tailDry), 0.01, "\(cfg.name): Delay must produce audible echo tail")
        }
    }

    func testChannelMixBypassedPCFDrainsCleanlyWithoutStaleRinging() throws {
        let e = try XCTUnwrap(redbird_engine_create(48000, 512))
        defer { redbird_engine_destroy(e) }
        redbird_engine_set_parameter(e, 0x7400, 1) // channel-mix mode
        redbird_engine_set_parameter(e, 0x5002, 1) // PCF global ON
        redbird_engine_set_parameter(e, 0x3020, 0) // 808 PCF OFF (bypassed)
        redbird_engine_set_parameter(e, 0x5005, 0.05)
        redbird_engine_set_parameter(e, 0x5006, 1.0) // max Q resonance
        let sample = [Float](repeating: 0.6, count: 4096)
        redbird_engine_load_sample(e, 1000, sample, Int32(sample.count), 48000)
        redbird_engine_trigger_drum(e, 2, 1, 1.0, 0.5, 1.0, 1.0, false, 0.5)
        var l = [Float](repeating: 0, count: 512), r = l
        for _ in 0..<4 { redbird_engine_render(e, 512, &l, &r) }

        // Silence the drum, then enable PCF on 808 — there must be zero stale resonant burst!
        redbird_engine_all_notes_off(e)
        redbird_engine_set_parameter(e, 0x3020, 1)
        var peakAfterEnable: Float = 0
        for _ in 0..<8 {
            redbird_engine_render(e, 512, &l, &r)
            peakAfterEnable = max(peakAfterEnable, l.map(abs).max() ?? 0)
        }
        XCTAssertLessThan(peakAfterEnable, 0.0001, "Bypassed channel PCF must not accumulate resonant ringing")
    }

    func testNativeLiveSampleBankSwapIsInstantAndClickFreeDuringActiveDecay() throws {
        let e = try XCTUnwrap(redbird_engine_create(48000, 512))
        defer { redbird_engine_destroy(e) }
        // Bank A: smooth low-frequency 100 Hz sine kick (long decay)
        let bankA: [Float] = (0..<8192).map { Float(sin(2.0 * .pi * 100.0 * Double($0) / 48000.0) * 0.7) }
        // Bank B: high-frequency 1200 Hz sine kick (clearly distinct)
        let bankB: [Float] = (0..<8192).map { Float(sin(2.0 * .pi * 1200.0 * Double($0) / 48000.0) * 0.7) }

        redbird_engine_load_sample(e, 1000, bankA, Int32(bankA.count), 48000)
        redbird_engine_set_parameter(e, 0x3008, 1.0)
        redbird_engine_set_parameter(e, 0x301b, 0.9)
        redbird_engine_set_parameter(e, 0x5000, 0.9)
        redbird_engine_trigger_drum(e, 2, 1, 1.0, 0.5, 1.0, 1.0, false, 0.5)

        // Render first 512 frames while Bank A is loudly ringing
        var preL = [Float](repeating: 0, count: 512), preR = preL
        redbird_engine_render(e, 512, &preL, &preR)
        let lastBeforeSwap = preL[511]
        XCTAssertGreaterThan(preL.map(abs).max() ?? 0, 0.05)

        // Hot-swap to Bank B MID-DECAY without stopping or silencing!
        let newBank = try XCTUnwrap(redbird_sample_bank_create())
        redbird_sample_bank_set(newBank, 1000, bankB, Int32(bankB.count), 48000)
        XCTAssertTrue(redbird_engine_swap_drum_samples(e, 2, newBank))

        // Render next 512 frames: decaying Bank A voice must continue smoothly across the boundary!
        var postL = [Float](repeating: 0, count: 512), postR = postL
        redbird_engine_render(e, 512, &postL, &postR)
        XCTAssertTrue(postL.allSatisfy(\.isFinite))
        // Compute max normal sample-to-sample step inside preL, then verify boundary jump has no click!
        var maxPreStep: Float = 0
        for i in 1..<preL.count { maxPreStep = max(maxPreStep, abs(preL[i] - preL[i - 1])) }
        let boundaryJump = abs(postL[0] - lastBeforeSwap)
        XCTAssertLessThan(boundaryJump, max(0.02, maxPreStep * 2.0), "Live sample-bank swap must produce zero discontinuity click across the swap boundary")
        XCTAssertGreaterThan(postL.prefix(64).map(abs).max() ?? 0, 0.02, "Decaying voice must not be hard-cut to zero on swap")

        // Now trigger the next hit: it must IMMEDIATELY play Bank B (1200 Hz, far higher zero-crossing rate than 100 Hz)!
        redbird_engine_trigger_drum(e, 2, 1, 1.0, 0.5, 1.0, 1.0, false, 0.5)
        var hitL = [Float](repeating: 0, count: 2048), hitR = hitL
        redbird_engine_render(e, 2048, &hitL, &hitR)
        var zeroCrossings = 0
        for i in 1..<hitL.count where (hitL[i - 1] <= 0 && hitL[i] > 0) || (hitL[i - 1] >= 0 && hitL[i] < 0) {
            zeroCrossings += 1
        }
        // 1200 Hz over 2048/48000 s (~0.0427 s) has ~102 zero crossings; 100 Hz has ~8!
        XCTAssertGreaterThan(zeroCrossings, 50, "Next hit after live swap must immediately use the new sample bank")

        // Host reclamation after voice replacement must succeed cleanly
        redbird_engine_reclaim_drum_samples(e)
    }
}
