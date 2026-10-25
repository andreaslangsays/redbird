import XCTest
import AVFoundation
import AudioToolbox
import Darwin
import RealtimeSupport
import RedbirdNativeEngine
@testable import RedbirdCore

final class AudioUnitRenderTests: XCTestCase {
    func unit() throws -> RackAudioUnit {
        let au = try RackAudioUnit(componentDescription: RackAudioUnit.componentDescription, options: [])
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        au.sampleURLs = Dictionary(uniqueKeysWithValues: (1000...1045).map { ($0, root.appendingPathComponent("Sources/Assets/Audio/\($0)")) })
        try au.allocateRenderResources()
        return au
    }
    func render(_ au: RackAudioUnit, frames: Int = 256, sampleTime: Double = 0, bus: Int = 0, event: UnsafePointer<AURenderEvent>? = nil) -> [Float] {
        let list = AudioBufferList.allocate(maximumBuffers: 2)
        let l = UnsafeMutablePointer<Float>.allocate(capacity: frames), r = UnsafeMutablePointer<Float>.allocate(capacity: frames)
        l.initialize(repeating: 99, count: frames); r.initialize(repeating: 99, count: frames)
        defer { l.deallocate(); r.deallocate(); list.unsafeMutablePointer.deallocate() }
        list[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(frames*4), mData: l)
        list[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(frames*4), mData: r)
        var flags = AudioUnitRenderActionFlags()
        var time = AudioTimeStamp(); time.mSampleTime = sampleTime; time.mFlags = .sampleTimeValid
        XCTAssertEqual(au.internalRenderBlock(&flags, &time, AUAudioFrameCount(frames), bus, list.unsafeMutablePointer, event, nil), noErr)
        return Array(UnsafeBufferPointer(start: l, count: frames))
    }
    func midi(_ status: UInt8 = 0x90, note: UInt8 = 48, velocity: UInt8 = 110, at: Int64 = 64) -> AURenderEvent {
        var e = AURenderEvent(); e.MIDI.eventType = .MIDI; e.MIDI.eventSampleTime = at; e.MIDI.length = 3
        e.MIDI.data = (status, note, velocity); return e
    }
    func testNativeLookaheadLatencyIsReportedToHost() throws {
        let au = try unit(); defer { au.deallocateRenderResources() }
        XCTAssertEqual(au.latency, Double(ceil(44100 * 0.003)) / 44100, accuracy: 1e-9)
    }
    func testMIDIStartsAtHostSampleOffsetAndInstancesStayIndependent() throws {
        let a = try unit(), b = try unit(); defer { a.deallocateRenderResources(); b.deallocateRenderResources() }
        var event = midi()
        let audio = withUnsafePointer(to: &event) { render(a, event: $0) }
        let onset = 64 + Int((a.latency * 44100).rounded())
        XCTAssertTrue(audio.prefix(onset).allSatisfy { $0 == 0 })
        XCTAssertGreaterThan(audio.dropFirst(onset).map { abs($0) }.max() ?? 0, 0.0001)
        XCTAssertTrue(render(b).allSatisfy { $0 == 0 })
    }
    func testAllStableParametersAreExposedAndAutomationMutesAtOffset() throws {
        let au = try unit(); defer { au.deallocateRenderResources() }
        XCTAssertEqual(au.parameterTree?.allParameters.count, ParameterID.allCases.count)
        var on = midi(at: 0)
        _ = withUnsafePointer(to: &on) { render(au, event: $0) }
        var p = AURenderEvent(); p.parameter.eventType = .parameter
        p.parameter.eventSampleTime = 320; p.parameter.parameterAddress = ParameterID.fxMasterVolume.audioUnitAddress; p.parameter.value = 0
        let audio = withUnsafePointer(to: &p) { render(au, sampleTime: 256, event: $0) }
        XCTAssertGreaterThan(audio.prefix(64).map { abs($0) }.max() ?? 0, 0.0001)
        XCTAssertTrue(audio.dropFirst(64 + Int((au.latency * 44100).rounded())).allSatisfy { $0 == 0 })
    }
    func testFullStateRoundTripsWithoutOpeningView() throws {
        let au = try unit(), other = try unit(); defer { au.deallocateRenderResources(); other.deallocateRenderResources() }
        au.setParameter(.peakProtection, value: 0.8)
        au.setParameter(.slopeEngineJunoDCO, value: 12)
        au.setParameter(.resonanceEngineJunoDCO, value: 1.3)
        au.parameterTree?.parameter(withAddress: ParameterID.s1Cutoff.audioUnitAddress)?.value = 0.23
        XCTAssertEqual(au.parameterValue(.s1Cutoff), 0.23, accuracy: 0.001)
        let state = try XCTUnwrap(au.fullStateForDocument)
        other.fullState = state
        XCTAssertEqual(other.parameterTree?.parameter(withAddress: ParameterID.s1Cutoff.audioUnitAddress)?.value ?? -1, 0.23, accuracy: 0.001)
        XCTAssertEqual(other.parameterValue(.peakProtection), 0.8)
        XCTAssertEqual(other.parameterValue(.slopeEngineJunoDCO), 12)
        XCTAssertEqual(other.parameterValue(.resonanceEngineJunoDCO), 1.3)
        XCTAssertNotNil(state["rackSong"] as? Data)
        var oldState = state
        var values = try XCTUnwrap(state["auParameters"] as? [String: Float])
        for id in [ParameterID.peakProtection] + ParameterID.filterSlopeIDs + ParameterID.resonanceScaleIDs { values.removeValue(forKey: String(id.audioUnitAddress)) }
        oldState["auParameters"] = values
        other.fullState = oldState
        XCTAssertEqual(other.parameterValue(.peakProtection), 0.5)
        XCTAssertEqual(other.parameterValue(.slopeEngineJunoDCO), 24)
        XCTAssertEqual(other.parameterValue(.resonanceEngineJunoDCO), 1)
    }
    func testLinkedEventsSustainAndPanicRespectOffsets() throws {
        let au = try unit(); defer { au.deallocateRenderResources() }
        au.setParameter(.s1Engine, value: 1)
        let events = UnsafeMutablePointer<AURenderEvent>.allocate(capacity: 5)
        defer { events.deallocate() }
        events[0] = midi(note: 60, at: 0)
        events[1] = midi(0xb0, note: 64, velocity: 127, at: 32)
        events[2] = midi(0x80, note: 60, velocity: 0, at: 64)
        events[3] = midi(0xb0, note: 120, velocity: 0, at: 128)
        events[4] = midi(at: 1000) // future event must not begin inside this block
        for i in 0..<4 { events[i].head.next = events.advanced(by: i+1) }
        let audio = render(au, frames: 512, event: UnsafePointer(events))
        let delay = Int((au.latency * 44100).rounded())
        XCTAssertTrue(audio.prefix(delay).allSatisfy { $0 == 0 })
        XCTAssertGreaterThan(audio[(70 + delay)..<(128 + delay)].map { abs($0) }.max() ?? 0, 0.0001)
        XCTAssertEqual(audio.dropFirst(128 + delay).map(abs).max() ?? 0, 0)
        XCTAssertEqual(render(au, sampleTime: 512).map(abs).max() ?? 0, 0)
    }
    func testHostTransportAndTempoDriveSequencerAndStopVoices() throws {
        let au = try unit(); au.deallocateRenderResources()
        var moving = true
        au.transportStateBlock = { flags, _, _, _ in flags?.pointee = moving ? .moving : []; return true }
        au.musicalContextBlock = { tempo, _, _, _, _, _ in tempo?.pointee = 123; return true }
        try au.allocateRenderResources(); defer { au.deallocateRenderResources() }
        var event = midi(at: 0)
        _ = withUnsafePointer(to: &event) { render(au, event: $0) }
        XCTAssertTrue(au.kernel.telemetry?.isPlaying == true)
        XCTAssertEqual(au.kernel.telemetry?.samplesPerStep ?? 0, 44100 * 60 / (123 * 4), accuracy: 0.001)
        moving = false
        XCTAssertEqual(render(au, sampleTime: 256).map(abs).max() ?? 0, 0)
        XCTAssertTrue(au.kernel.telemetry?.isPlaying == false)
    }
    func testStateKeepsModernPatchAndExclusiveRoutesAndRejectsInvalidSong() throws {
        let a = try unit(), b = try unit(); defer { a.deallocateRenderResources(); b.deallocateRenderResources() }
        a.setParameter(.s1Engine, value: 3); a.setParameter(.s1Attack, value: 0.17)
        a.setParameter(.s1PcfOn, value: 0.75)
        XCTAssertEqual(a.parameterValue(.s1PcfOn), 1)
        a.setParameter(.d9PcfOn, value: 1)
        a.midiTarget = 3; a.midiChannel = 7
        let state = try XCTUnwrap(a.fullState)
        let doc = try RackDocumentCodec.decodeSong(try XCTUnwrap(state["rackSong"] as? Data))
        XCTAssertEqual(doc.synthPatches?.first?.kind, .supersaw)
        b.fullState = state
        XCTAssertNil(b.stateError)
        XCTAssertEqual(b.parameterValue(.s1Engine), 3)
        XCTAssertEqual(b.parameterValue(.s1Attack), 0.17, accuracy: 0.001)
        XCTAssertEqual(b.parameterValue(.s1PcfOn), 1); XCTAssertEqual(b.parameterValue(.d9PcfOn), 1)
        XCTAssertEqual(b.midiTarget, 3); XCTAssertEqual(b.midiChannel, 7)
        b.fullState = ["rackSong": Data("invalid".utf8)]
        XCTAssertNotNil(b.stateError)
        XCTAssertEqual(b.parameterValue(.s1Engine), 3)
    }
    func testHostCanRequestOwnedOutputBuffersAndOversizeIsRejected() throws {
        let au = try unit(); defer { au.deallocateRenderResources() }
        let buffers = AudioBufferList.allocate(maximumBuffers: 2); defer { buffers.unsafeMutablePointer.deallocate() }
        for i in 0..<2 { buffers[i] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 0, mData: nil) }
        var time = AudioTimeStamp(), flags = AudioUnitRenderActionFlags()
        let block = au.internalRenderBlock
        XCTAssertEqual(block(&flags, &time, 128, 0, buffers.unsafeMutablePointer, nil, nil), noErr)
        XCTAssertNotNil(buffers[0].mData); XCTAssertNotNil(buffers[1].mData)
        XCTAssertEqual(block(&flags, &time, 4097, 0, buffers.unsafeMutablePointer, nil, nil), kAudioUnitErr_TooManyFramesToProcess)
    }
    func testAudioUnitRenderDoesNotAllocateWithInjectedGuard() throws {
        #if DEBUG
        throw XCTSkip("Run optimized AU render tests with the allocation guard")
        #else
        guard let active = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "rb_guard_active"), let counter = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "rb_guard_count") else { throw XCTSkip("Inject DYLD allocation guard into the Release xctest process") }
        let enable = unsafeBitCast(active, to: (@convention(c) (Int32) -> Void).self)
        let count = unsafeBitCast(counter, to: (@convention(c) (Int32) -> UInt64).self)
        let au = try unit(); defer { au.deallocateRenderResources() }
        let block = au.internalRenderBlock
        let buffers = AudioBufferList.allocate(maximumBuffers: 2); defer { buffers.unsafeMutablePointer.deallocate() }
        for i in 0..<2 { buffers[i] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 0, mData: nil) }
        let events = UnsafeMutablePointer<AURenderEvent>.allocate(capacity: 5); defer { events.deallocate() }
        events[0] = midi(note: 48, at: 0); events[1] = midi(0xb0, note: 74, velocity: 80, at: 32)
        events[2] = midi(0xb0, note: 64, velocity: 127, at: 64)
        events[3] = midi(0x80, note: 48, velocity: 0, at: 96)
        events[4] = midi(0xb0, note: 120, velocity: 0, at: 128)
        for i in 0..<4 { events[i].head.next = events.advanced(by: i+1) }
        var flags = AudioUnitRenderActionFlags(), time = AudioTimeStamp()
        _ = block(&flags, &time, 256, 0, buffers.unsafeMutablePointer, events, nil)
        let before = count(0), frees = count(1)
        enable(1)
        var status: OSStatus = 0
        for i in 0..<256 {
            time.mSampleTime = Double((i+1)*256)
            for j in 0..<5 { events[j].head.eventSampleTime = Int64((i+1)*256+j*32) }
            status |= block(&flags, &time, 256, 0, buffers.unsafeMutablePointer, events, nil)
        }
        enable(0)
        XCTAssertGreaterThan(au.kernel.telemetry?.sampleClock ?? 0, 256)
        XCTAssertEqual(status, noErr); XCTAssertEqual(count(0) - before, 0); XCTAssertEqual(count(1) - frees, 0)
        #endif
    }

    func testMonoSynthReturnsToPreviouslyHeldNote() throws {
        let au = try unit(); defer { au.deallocateRenderResources() }
        var e = midi(note: 48, at: 0)
        _ = withUnsafePointer(to: &e) { render(au, event: $0) }
        e = midi(note: 60, at: 256)
        _ = withUnsafePointer(to: &e) { render(au, sampleTime: 256, event: $0) }
        e = midi(0x80, note: 60, velocity: 0, at: 512)
        _ = withUnsafePointer(to: &e) { render(au, sampleTime: 512, event: $0) }
        for i in 0..<20 { _ = render(au, sampleTime: Double(768+i*256)) }
        let audio = render(au, sampleTime: 5888)
        XCTAssertGreaterThan(audio.map { abs($0) }.max() ?? 0, 0.0001, "303 must resume the earlier held note")
    }

    func testOutputBusRejectsUnsupportedRateBeforeAllocation() throws {
        let au = try unit(); defer { au.deallocateRenderResources() }
        au.deallocateRenderResources()
        XCTAssertThrowsError(try au.outputBusses[0].setFormat(AVAudioFormat(standardFormatWithSampleRate: 11025, channels: 2)!))
        XCTAssertThrowsError(try au.outputBusses[0].setFormat(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!))
        let pcfParam = try XCTUnwrap(au.parameterTree?.parameter(withAddress: ParameterID.s1PcfOn.audioUnitAddress))
        XCTAssertFalse(pcfParam.flags.contains(.flag_IsGlobalMeta))
        let mixParam = try XCTUnwrap(au.parameterTree?.parameter(withAddress: ParameterID.s1IsMixOn.audioUnitAddress))
        XCTAssertFalse(mixParam.flags.contains(.flag_IsGlobalMeta))
        mixParam.value = 0.486328125
        try au.allocateRenderResources()
        XCTAssertEqual(au.parameterValue(.s1IsMixOn), 0.486328125, accuracy: 0.000001)
    }

    func testMultitimbralSamePitchReleasesEachSynthIndependently() throws {
        let au = try unit(); defer { au.deallocateRenderResources() }
        au.setParameter(.s1Engine, value: 1); au.setParameter(.s2Engine, value: 1)
        au.setParameter(.s1Release, value: 0); au.setParameter(.s2Release, value: 0)
        let e = UnsafeMutablePointer<AURenderEvent>.allocate(capacity: 2); defer { e.deallocate() }
        e[0] = midi(0x90, note: 60, at: 0); e[1] = midi(0x91, note: 60, at: 0); e[0].head.next = e+1
        _ = render(au, event: UnsafePointer(e))
        e[0] = midi(0x80, note: 60, velocity: 0, at: 256); e[1] = midi(0x81, note: 60, velocity: 0, at: 256); e[0].head.next = e+1
        _ = render(au, sampleTime: 256, event: UnsafePointer(e))
        for i in 2..<30 { _ = render(au, sampleTime: Double(i*256)) }
        XCTAssertLessThan(render(au, sampleTime: 7680).map(abs).max() ?? 1, 0.000001)
    }
    func testCloseWaitsForEveryCallbackBeforeAllowingResourceReplacement() throws {
        let au = try unit(); defer { au.deallocateRenderResources() }
        XCTAssertTrue(rt_callback_enter(au.kernel.mailbox.handle))
        let started = DispatchSemaphore(value: 0), ended = DispatchSemaphore(value: 0)
        DispatchQueue.global().async { started.signal(); au.renderer.close(); ended.signal() }
        XCTAssertEqual(started.wait(timeout: .now()+1), .success)
        let premature = ended.wait(timeout: .now()+0.3)
        rt_callback_leave(au.kernel.mailbox.handle)
        XCTAssertEqual(premature, .timedOut, "A timeout cannot authorize concurrent DSP replacement")
        if premature == .timedOut { XCTAssertEqual(ended.wait(timeout: .now()+1), .success) }
    }
    func testDrumEffectTailDoesNotLeakIntoSilentStem() throws {
        let engine = try XCTUnwrap(redbird_engine_create(44100, 256)); defer { redbird_engine_destroy(engine) }
        redbird_engine_load_sample(engine, 1000, [Float(1), 0], 2, 44100)
        redbird_engine_set_parameter(engine, 0x500e, 1); redbird_engine_set_parameter(engine, 0x301f, 1)
        redbird_engine_trigger_drum(engine, 2, 1, 1, 0.5, 1, 1, false, 0.5)
        let l = (0..<13).map { _ in UnsafeMutablePointer<Float>.allocate(capacity: 256) }, r = (0..<13).map { _ in UnsafeMutablePointer<Float>.allocate(capacity: 256) }
        defer { for p in l+r { p.deallocate() } }
        var lp = l.map { Optional($0) }, rp = r.map { Optional($0) }
        redbird_engine_render_multibus(engine, 256, &lp, &rp, 0)
        XCTAssertGreaterThan((0..<256).map { abs(l[4][$0]) }.max() ?? 0, 0)
        XCTAssertTrue((0..<256).allSatisfy { l[5][$0] == 0 && l[6][$0] == 0 && l[7][$0] == 0 }, "Kick FX cannot become snare/tom/hat audio")
    }

    func testChannelPanicLeavesOtherSynthSounding() throws {
        let au = try unit(); defer { au.deallocateRenderResources() }
        au.setParameter(.s1Engine, value: 1); au.setParameter(.s2Engine, value: 1)
        au.setParameter(.s1Release, value: 0)
        let e = UnsafeMutablePointer<AURenderEvent>.allocate(capacity: 2); defer { e.deallocate() }
        e[0] = midi(0x90, note: 60, at: 0); e[1] = midi(0x91, note: 64, at: 0); e[0].head.next = e+1
        _ = render(au, event: UnsafePointer(e))
        e[0] = midi(0xb0, note: 123, velocity: 0, at: 256)
        _ = render(au, sampleTime: 256, event: UnsafePointer(e))
        for i in 2..<30 { _ = render(au, sampleTime: Double(i*256)) }
        XCTAssertLessThan(render(au, sampleTime: 7680, bus: 1).map(abs).max() ?? 1, 0.000001)
        XCTAssertGreaterThan(render(au, sampleTime: 7680, bus: 2).map(abs).max() ?? 0, 0.0001)
    }

}
