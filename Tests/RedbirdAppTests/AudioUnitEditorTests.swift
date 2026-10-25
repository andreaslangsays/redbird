import XCTest
import RedbirdCore
import AVFoundation
@testable import Redbird

@MainActor final class AudioUnitEditorTests: XCTestCase {
    func testCustomPCFEditorAndHostStatePersistStepsAndIndependentControls() throws {
        let unit = try RackAudioUnit(componentDescription: RackAudioUnit.componentDescription, options: [])
        unit.sampleURLs=DrumSampleManager.bundledURLs()
        var editor:AudioEngine?=makeAudioUnitEditorEngine(unit:unit)
        var configuration=PCFConfiguration();configuration.mode = .custom;configuration.resize(to:64)
        configuration.steps[45]=0.91;configuration.maximumOpening=0.48;configuration.maximumResonance=0.42
        editor!.fxState.pcfConfiguration=configuration
        XCTAssertEqual(unit.currentSong().pcfConfiguration,configuration)
        XCTAssertEqual(unit.parameterValue(.pcfMode),1)
        XCTAssertEqual(unit.parameterValue(.customPcfMaxOpening),0.48)
        let state=try XCTUnwrap(unit.fullStateForDocument)
        let saved=try RackDocumentCodec.decodeSong(XCTUnwrap(state["rackSong"] as? Data))
        XCTAssertEqual(saved.pcfConfiguration,configuration)
        editor=nil
        let other=try RackAudioUnit(componentDescription:RackAudioUnit.componentDescription,options:[])
        other.sampleURLs=DrumSampleManager.bundledURLs();other.fullState=state
        XCTAssertNil(other.stateError)
        let restored=makeAudioUnitEditorEngine(unit:other);defer{restored.shutdown()}
        XCTAssertEqual(restored.fxState.pcfConfiguration,configuration)
        let classicFrequency=restored.fxState.pcfFreq
        restored.fxState.pcfConfiguration.frequency=0.2
        XCTAssertEqual(restored.fxState.pcfFreq,classicFrequency)
        other.setParameter(.customPcfMaxResonance,value:0.31)
        restored.synchronizeAudioUnitParameters()
        XCTAssertEqual(restored.fxState.pcfConfiguration.maximumResonance,0.31)
        XCTAssertEqual(restored.fxState.pcfConfiguration.steps.count,64)
        XCTAssertEqual(restored.fxState.pcfConfiguration.steps.last,configuration.steps.last)
    }
    func testFilterPreferencesEditOnlyTheHostedInstanceAndReadHostState() throws {
        let unit = try RackAudioUnit(componentDescription: RackAudioUnit.componentDescription, options: [])
        let name = "FilterPreferencesTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = SettingsStore(defaults: defaults)
        let original = store.profile
        unit.setParameter(.peakProtection, value: 0.27)
        unit.setParameter(.slopeEngineJunoDCO, value: 12)
        let view = FilterSettingsView(store: store, audioUnit: unit)
        XCTAssertEqual(view.peakBinding.wrappedValue, 0.27)
        XCTAssertEqual(view.slopeBinding(2).wrappedValue, 12)
        view.peakBinding.wrappedValue = 0.8
        view.slopeBinding(2).wrappedValue = 24
        view.resonanceBinding(2).wrappedValue = 1.2
        XCTAssertEqual(unit.parameterValue(.peakProtection), 0.8)
        XCTAssertEqual(unit.parameterValue(.slopeEngineJunoDCO), 24)
        XCTAssertEqual(unit.parameterValue(.resonanceEngineJunoDCO), 1.2)
        XCTAssertEqual(store.profile, original)
        unit.setParameter(.peakProtection, value: 0.63)
        XCTAssertEqual(view.peakBinding.wrappedValue, 0.63)
    }
    func testEditorUsesHostKernelAndPreservesAutomationAndStateAfterClosingView() throws {
        let unit = try RackAudioUnit(componentDescription: RackAudioUnit.componentDescription, options: [])
        unit.sampleURLs = DrumSampleManager.bundledURLs()
        unit.setParameter(.s1Cutoff, value: 0.23); unit.setParameter(.s1Engine, value: 2)
        var editor: AudioEngine? = makeAudioUnitEditorEngine(unit: unit)
        XCTAssertTrue(editor?.synthScopeSource === unit.kernel)
        XCTAssertEqual(editor?.synth1State.cutoff ?? -1, 0.23, accuracy: 0.001)
        XCTAssertEqual(editor?.synth1State.engineKind, .junoDCO)
        editor?.synth1State.cutoff = 0.4
        XCTAssertEqual(unit.parameterValue(.s1Cutoff), 0.4, accuracy: 0.001)
        unit.setParameter(.s1Cutoff, value: 0.71)
        editor?.pollTelemetry()
        XCTAssertEqual(editor?.synth1State.cutoff ?? -1, 0.71, accuracy: 0.001)
        editor?.synth1State.editPianoStep(0, midiNote: 48, rest: false, accent: true)
        editor = nil
        let data = try XCTUnwrap(unit.fullState?["rackSong"] as? Data)
        let document = try RackDocumentCodec.decodeSong(data)
        XCTAssertFalse(document.patterns303One[0].steps[0].isRest)
        XCTAssertEqual(document.patterns303One[0].steps[0].midiNoteNumber, 48)
    }
    func testOpeningEditorDoesNotRestartHostPlayback() throws {
        let unit = try RackAudioUnit(componentDescription: RackAudioUnit.componentDescription, options: [])
        unit.sampleURLs = DrumSampleManager.bundledURLs()
        unit.transportStateBlock = { flags, _, _, _ in flags?.pointee = .moving; return true }
        try unit.allocateRenderResources(); defer { unit.deallocateRenderResources() }
        let buffers = AudioBufferList.allocate(maximumBuffers: 2); defer { buffers.unsafeMutablePointer.deallocate() }
        for i in 0..<2 { buffers[i] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 0, mData: nil) }
        var flags = AudioUnitRenderActionFlags(), time = AudioTimeStamp()
        let block = unit.internalRenderBlock
        XCTAssertEqual(block(&flags, &time, 256, 0, buffers.unsafeMutablePointer, nil, nil), noErr)
        XCTAssertEqual(unit.kernel.telemetry?.sampleClock, 256)
        _ = makeAudioUnitEditorEngine(unit: unit)
        time.mSampleTime = 256
        XCTAssertEqual(block(&flags, &time, 256, 0, buffers.unsafeMutablePointer, nil, nil), noErr)
        XCTAssertEqual(unit.kernel.telemetry?.sampleClock, 512, "Opening the editor must not reprepare or rewind the audio owner")
        XCTAssertTrue(unit.kernel.telemetry?.isPlaying == true)
    }

    func testHostReallocationPreservesEditorPatternsSelectionsAndKits() throws {
        let unit = try RackAudioUnit(componentDescription: RackAudioUnit.componentDescription, options: [])
        unit.sampleURLs = DrumSampleManager.bundledURLs()
        try unit.allocateRenderResources(); defer { unit.deallocateRenderResources() }
        let editor = makeAudioUnitEditorEngine(unit: unit)
        editor.synth1State.selectedPatternInBank = 2
        editor.synth1State.editPianoStep(0, midiNote: 51, rest: false, accent: true)
        unit.deallocateRenderResources(); try unit.allocateRenderResources()
        let doc = unit.currentSong()
        XCTAssertEqual(doc.selections[0], 2)
        XCTAssertFalse(doc.patterns303One[2].steps[0].isRest)
        XCTAssertEqual(doc.patterns303One[2].steps[0].midiNoteNumber, 51)
    }

    func testKitOnlyChangeIsIncludedInHostStateImmediately() async throws {
        let unit = try RackAudioUnit(componentDescription: RackAudioUnit.componentDescription, options: [])
        unit.sampleURLs = DrumSampleManager.bundledURLs()
        try unit.allocateRenderResources(); defer { unit.deallocateRenderResources() }
        let editor = makeAudioUnitEditorEngine(unit: unit)
        let kit = try XCTUnwrap(BuiltinModCatalog.presets.first)
        try await editor.loadBuiltinMod(kit, unit: 2)
        let document = try RackDocumentCodec.decodeSong(try XCTUnwrap(unit.fullState?["rackSong"] as? Data))
        XCTAssertEqual(document.drumKitIDs?[0], kit.id)
    }

}
