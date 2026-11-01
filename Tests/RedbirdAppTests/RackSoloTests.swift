import XCTest
import RedbirdCore
import AVFoundation
import SwiftUI
import AppKit
@testable import Redbird

@MainActor final class RackSoloTests: XCTestCase {
    func testSoloIsAdditiveAndRestoresMixChoices() {
        let solo = RackSoloState()
        XCTAssertTrue(solo.isAudible(unit: 0, mixOn: true))
        XCTAssertFalse(solo.isAudible(unit: 1, mixOn: false))
        solo.toggle(unit: 1)
        XCTAssertTrue(solo.isSolo(unit: 1))
        XCTAssertTrue(solo.isAudible(unit: 1, mixOn: false))
        XCTAssertFalse(solo.isAudible(unit: 0, mixOn: true))
        solo.toggle(unit: 3)
        XCTAssertEqual(solo.mask, 10)
        XCTAssertTrue(solo.isAudible(unit: 1, mixOn: false))
        XCTAssertTrue(solo.isAudible(unit: 3, mixOn: true))
        solo.toggle(unit: 1)
        solo.toggle(unit: 3)
        XCTAssertEqual(solo.mask, 0)
        XCTAssertFalse(solo.isAudible(unit: 1, mixOn: false))
        solo.toggle(unit: -1); solo.toggle(unit: 4)
        XCTAssertEqual(solo.mask, 0)
    }

    func testSoloCommandBackpressureKeepsLatestMaskAcrossStop() {
        let mailbox = EngineMailbox()
        let controller = EngineController(mailbox: mailbox)
        for _ in 0..<1024 { XCTAssertTrue(mailbox.trySubmit(.testValue(0))) }
        controller.setSoloMask(1)
        controller.setSoloMask(10)
        controller.stop()
        for _ in 0..<1024 { _ = mailbox.pop() }
        controller.flushPending()
        let command = mailbox.pop()
        XCTAssertEqual(command?.storage.kind, 11)
        XCTAssertEqual(command?.integer, 10)
        XCTAssertNil(mailbox.pop())
    }

    func testMountedSoloButtonsFitBothMixerLayoutsAndReflectSelection() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        let root = HStack(alignment: .top, spacing: 8) {
            RackMixerStrip(state: engine.synth1State, solo: engine.soloState, unit: 0)
            RackMixerStrip(state: engine.tr808State, solo: engine.soloState, unit: 2, compact: true)
            RackMixerStrip(state: engine.tr909State, solo: engine.soloState, unit: 3, compact: true)
        }.environmentObject(RackMIDILearnSession())
        let view = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 472, height: 226), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = view; window.orderFront(nil)
        defer { window.orderOut(nil) }
        func snapshot() throws -> Data {
            RunLoop.main.run(until: Date().addingTimeInterval(0.03))
            view.layoutSubtreeIfNeeded()
            let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: rep)
            return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        }
        let before = try snapshot()
        engine.soloState.toggle(unit: 0)
        engine.soloState.toggle(unit: 2)
        let selected = try snapshot()
        XCTAssertNotEqual(before, selected)
        try selected.write(to: URL(fileURLWithPath: "/tmp/redbird-solo-panels.png"))
        XCTAssertEqual(view.fittingSize.height, RackDesignLayout.drumBodyHeight, accuracy: 0.5)
    }

    func testSoloDoesNotRewriteSavedMixAndResetsOnSongLoad() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        engine.synth1State.isMixOn = false
        engine.soloState.toggle(unit: 0)
        XCTAssertFalse(engine.synth1State.isMixOn)
        XCTAssertTrue(engine.synth2State.isMixOn)
        let song = engine.songDocument(title: "Solo test")
        let mix = try XCTUnwrap(song.parameters.first { $0.address == UInt32(ParameterID.s1IsMixOn.nativeParameter!.rawValue) })
        XCTAssertEqual(mix.value, 0)
        try engine.restoreSong(song)
        XCTAssertEqual(engine.soloState.mask, 0)
        XCTAssertFalse(engine.synth1State.isMixOn)
    }

    func testSoloSurvivesBackendReplacementAndAffectsLiveAudio() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        engine.synth1State.isMixOn = false
        engine.soloState.toggle(unit: 0)
        try engine.selectBackend(.legacy)
        XCTAssertEqual(engine.soloState.mask, 1)
        try engine.selectBackend(.cxxDirect)
        engine.controller.liveNoteOn(unit: 0, note: 48, velocity: 1)
        var left = [Float](repeating: 0, count: 4096), right = left
        engine.renderOffline(frameCount: 4096, left: &left, right: &right)
        XCTAssertGreaterThan(left.map(abs).max() ?? 0, 0.0001)
        engine.soloState.reset()
        engine.controller.livePanic()
        engine.controller.liveNoteOn(unit: 0, note: 48, velocity: 1)
        engine.renderOffline(frameCount: 4096, left: &left, right: &right)
        XCTAssertLessThan(left.map(abs).max() ?? 0, 0.000001)
    }

    func testSoloMaskOverridesLaterHostMixAutomationOnEveryBackend() throws {
        for backend in SoundEngineBackend.allCases {
            let engine = AudioEngine(startDevice: false, startPolling: false, backend: backend)
            defer { engine.shutdown() }
            engine.fxState.delayOn = false
            engine.synth1State.isMixOn = false
            engine.soloState.toggle(unit: 0)
            var left = [Float](repeating: 0, count: 2048), right = left
            engine.renderOffline(frameCount: 2048, left: &left, right: &right)
            // Host automation arrives after the monitor command; solo still wins.
            engine.synthScopeSource.applyHostEvent(.init(kind: 1, parameter: ParameterID.s1IsMixOn.rawValue, value: 0))
            engine.previewNote(unit: 1, midiNote: 48)
            engine.renderOffline(frameCount: 2048, left: &left, right: &right)
            XCTAssertGreaterThan(left.map(abs).max() ?? 0, 0.0001, "\(backend)")
            engine.soloState.reset()
            engine.renderOffline(frameCount: 2048, left: &left, right: &right)
            let delay = Int((engine.synthScopeSource.outputLatency * 44100).rounded())
            XCTAssertLessThan(left.dropFirst(delay).map(abs).max() ?? 0, 0.000001, "\(backend)")
        }
    }

    func testAudioUnitSoloPreservesHostMixParametersAndAutomation() throws {
        let unit = try RackAudioUnit(componentDescription: RackAudioUnit.componentDescription, options: [])
        unit.sampleURLs = DrumSampleManager.bundledURLs()
        unit.setParameter(.s1IsMixOn, value: 0)
        let editor = makeAudioUnitEditorEngine(unit: unit)
        editor.soloState.toggle(unit: 0)
        XCTAssertEqual(unit.parameterValue(.s1IsMixOn), 0)
        XCTAssertEqual(unit.parameterValue(.s2IsMixOn), 1)
        editor.synchronizeAudioUnitParameters()
        XCTAssertFalse(editor.synth1State.isMixOn)
        unit.setParameter(.s2IsMixOn, value: 0)
        editor.synchronizeAudioUnitParameters()
        XCTAssertFalse(editor.synth2State.isMixOn)
        editor.soloState.reset()
        XCTAssertEqual(unit.parameterValue(.s1IsMixOn), 0)
        XCTAssertEqual(unit.parameterValue(.s2IsMixOn), 0)
    }

    func testAudioUnitSongRestoreClearsSoloWithoutAnOpenEditor() throws {
        let unit = try RackAudioUnit(componentDescription: RackAudioUnit.componentDescription, options: [])
        unit.sampleURLs = DrumSampleManager.bundledURLs()
        try unit.allocateRenderResources()
        defer { unit.deallocateRenderResources() }
        let saved = try XCTUnwrap(unit.fullState)
        var editor: AudioEngine? = makeAudioUnitEditorEngine(unit: unit)
        editor?.soloState.toggle(unit: 0)
        let buffers = AudioBufferList.allocate(maximumBuffers: 2)
        defer { buffers.unsafeMutablePointer.deallocate() }
        for i in 0..<2 { buffers[i] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 0, mData: nil) }
        var flags = AudioUnitRenderActionFlags(), time = AudioTimeStamp()
        let render = unit.internalRenderBlock
        XCTAssertEqual(render(&flags, &time, 256, 2, buffers.unsafeMutablePointer, nil, nil), noErr)
        editor = nil
        unit.fullState = saved
        XCTAssertNil(unit.stateError)
        unit.kernel.applyHostEvent(.init(kind: 4, unit: 1, integer: 48, generation: unit.kernel.mailbox.transportGeneration))
        time.mSampleTime = 256
        XCTAssertEqual(render(&flags, &time, 256, 2, buffers.unsafeMutablePointer, nil, nil), noErr)
        let data = try XCTUnwrap(buffers[0].mData).assumingMemoryBound(to: Float.self)
        XCTAssertGreaterThan(UnsafeBufferPointer(start: data, count: 256).map(abs).max() ?? 0, 0.0001)
    }

    func testRackPresetSupportsSeveralPCFSources() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        engine.synth1State.pcfOn = true
        engine.tr808State.pcfOn = true
        let preset = try engine.rackPreset(name: "Shared PCF")
        XCTAssertNoThrow(try preset.validate())
        let document = PresetDocument.rack(preset)
        try engine.restorePreset(document, unit: nil)
        XCTAssertTrue(engine.synth1State.pcfOn)
        XCTAssertTrue(engine.tr808State.pcfOn)
    }

    func testSeveralPCFSourcesSurviveSongRoundTripAndBackendSwitch() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        engine.synth1State.pcfOn = true
        engine.synth2State.pcfOn = true
        engine.tr808State.pcfOn = true
        engine.tr909State.pcfOn = true
        XCTAssertTrue(engine.synth1State.pcfOn && engine.synth2State.pcfOn && engine.tr808State.pcfOn && engine.tr909State.pcfOn)
        let song = try RackDocumentCodec.decodeSong(RackDocumentCodec.encode(engine.songDocument(title: "PCF sources")))
        try engine.restoreSong(song)
        XCTAssertTrue(engine.synth1State.pcfOn && engine.synth2State.pcfOn && engine.tr808State.pcfOn && engine.tr909State.pcfOn)
        for backend in SoundEngineBackend.allCases {
            try engine.selectBackend(backend)
            var left = [Float](repeating: 0, count: 128), right = left
            engine.renderOffline(frameCount: 128, left: &left, right: &right)
            XCTAssertEqual(engine.synthScopeSource.telemetry?.pcfRoutingMask, 15, "\(backend)")
        }
    }
}
