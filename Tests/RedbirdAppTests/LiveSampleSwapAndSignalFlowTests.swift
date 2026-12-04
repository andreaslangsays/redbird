import XCTest
import RealtimeSupport
import RedbirdCore
@testable import Redbird

@MainActor final class LiveSampleSwapAndSignalFlowTests: XCTestCase {
    func testBuiltinModSwapDuringActivePlaybackContinuesUninterruptedAndClickFree() async throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        engine.synth1State.isMixOn = false
        engine.synth2State.isMixOn = false
        engine.tr909State.isMixOn = false
        engine.fxState.delayOn = false
        engine.clock.bpm = 140
        engine.tr808State.clearCurrentPattern()
        engine.tr808State.patterns[0].setStep(instrument: TR808Instrument.bassDrum.rawValue, step: 0, on: true)
        engine.tr808State.patterns[0].setStep(instrument: TR808Instrument.bassDrum.rawValue, step: 4, on: true)
        engine.tr808State.patterns[0].setStep(instrument: TR808Instrument.bassDrum.rawValue, step: 8, on: true)
        engine.tr808State.patterns[0].setStep(instrument: TR808Instrument.bassDrum.rawValue, step: 12, on: true)

        engine.startPlayback()
        XCTAssertTrue(engine.clock.isPlaying)

        // Render 1024 frames while BD is actively playing
        var beforeL = [Float](repeating: 0, count: 1024), beforeR = beforeL
        engine.renderOffline(frameCount: 1024, left: &beforeL, right: &beforeR)
        let peakBefore = beforeL.map(abs).max() ?? 0
        XCTAssertGreaterThan(peakBefore, 0.02, "Factory 808 kick must sound before swap")

        var telBefore = RTTelemetry()
        XCTAssertTrue(rt_read_telemetry(engine.controller.mailbox.handle, &telBefore))
        XCTAssertEqual(telBefore.playing, 1)
        let clockBefore = telBefore.sampleClock

        // Swap to a different built-in sound pack WHILE PLAYING!
        let mod = try XCTUnwrap(BuiltinModCatalog.presets.first { $0.name == "Poison" })
        try await engine.loadBuiltinMod(mod, unit: 2)

        // Playback MUST NOT have stopped!
        XCTAssertTrue(engine.clock.isPlaying, "Switching drum sample set must NOT stop playback")
        XCTAssertEqual(engine.builtinModID(unit: 2), mod.id)

        // Render next 1024 frames: transport clock must continue seamlessly and output must have zero discontinuity blip
        var afterL = [Float](repeating: 0, count: 1024), afterR = afterL
        engine.renderOffline(frameCount: 1024, left: &afterL, right: &afterR)
        XCTAssertTrue(afterL.allSatisfy(\.isFinite))
        var maxStepBefore: Float = 0
        for i in 1..<beforeL.count { maxStepBefore = max(maxStepBefore, abs(beforeL[i] - beforeL[i - 1])) }
        let boundaryJump = abs(afterL[0] - beforeL[1023])
        XCTAssertLessThan(boundaryJump, max(0.05, maxStepBefore * 2.5), "Live kit swap must not introduce an audio click at the swap boundary")

        var telAfter = RTTelemetry()
        XCTAssertTrue(rt_read_telemetry(engine.controller.mailbox.handle, &telAfter))
        XCTAssertEqual(telAfter.playing, 1, "Kernel transport must stay playing without pause")
        XCTAssertEqual(telAfter.sampleClock, clockBefore + 1024, "Sample clock must continue uninterrupted across live kit swap")
    }

    func testAudioUnitReplaceSamplesHotSwapsWithoutStoppingAllocatedHostPlayback() throws {
        let au = try RackAudioUnit(componentDescription: RackAudioUnit.componentDescription)
        au.sampleURLs = DrumSampleManager.bundledURLs()
        try au.allocateRenderResources()
        defer { au.deallocateRenderResources() }

        let mod = try XCTUnwrap(BuiltinModCatalog.presets.first { $0.name == "Poison" })
        let fallback = DrumSampleManager.bundledURLs()
        let modSamples = try prepareSamples(urls: mod.sampleURLs(fallback: fallback))

        // Start playback on the kernel directly, render a block, then hot-swap samples
        _ = au.kernel.mailbox.trySubmit(.play(generation: au.kernel.mailbox.transportGeneration))
        var l = [Float](repeating: 0, count: 256), r = l
        au.kernel.render(frameCount: 256, left: &l, right: &r)
        let beforeClock = au.kernel.telemetry?.sampleClock ?? 0
        XCTAssertTrue(au.kernel.telemetry?.isPlaying == true)

        try au.replaceSamples(modSamples, unit: 2)

        au.kernel.render(frameCount: 256, left: &l, right: &r)
        XCTAssertTrue(au.kernel.telemetry?.isPlaying == true, "AU live sample swap must not stop playback")
        XCTAssertEqual(au.kernel.telemetry?.sampleClock, beforeClock + 256, "AU live sample swap must keep sampleClock continuous")
    }

    func testNewSongResetsSongArrangementAndSoloState() {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        engine.soloState.toggle(unit: 2)
        engine.songState.setMode(.song)
        XCTAssertEqual(engine.soloState.mask, 4)
        XCTAssertEqual(engine.songState.arrangement.mode, .song)

        engine.newSong()
        XCTAssertEqual(engine.soloState.mask, 0)
        XCTAssertEqual(engine.songState.arrangement.mode, .pattern)
    }
}
