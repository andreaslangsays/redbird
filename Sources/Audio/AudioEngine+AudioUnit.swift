import AppKit
import SwiftUI
import RedbirdCore

@MainActor public func makeAudioUnitRackController(unit: RackAudioUnit) -> NSViewController {
    let engine = makeAudioUnitEditorEngine(unit: unit)
    return AURackHostingController(engine: engine, unit: unit)
}

@MainActor final class AURackHostingController: NSHostingController<AudioUnitRackView> {
    private let engine: AudioEngine
    
    init(engine: AudioEngine, unit: RackAudioUnit) {
        self.engine = engine
        super.init(rootView: AudioUnitRackView(engine: engine, unit: unit))
    }
    
    @MainActor required dynamic init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func viewDidAppear() {
        super.viewDidAppear()
        engine.startMeterPolling()
    }
    
    override func viewWillDisappear() {
        super.viewWillDisappear()
        engine.stopMeterPolling()
    }
}

@MainActor func makeAudioUnitEditorEngine(unit: RackAudioUnit) -> AudioEngine {
    let engine = AudioEngine(startDevice: false, startPolling: false, audioUnit: unit)
    
    // Initialize engine with song document from AU if available
    let initialDoc = unit.currentSong()
    engine.controller.withPatternLaunchBatch { try? engine.restoreSong(initialDoc, preservingHostTransport: true) }

    engine.controller.parameterSink = { [weak engine, weak unit] id, value in
        guard engine?.suppressAUParameterFeedback == false else { return }
        unit?.setParameter(id, value: value)
    }
    
    engine.controller.mixerSink = { [weak engine, weak unit] configuration in
        guard engine?.suppressAUParameterFeedback == false else { return true }
        return unit?.setMixerConfiguration(configuration) ?? false
    }

    engine.controller.songSink = { [weak engine, weak unit] arrangement in
        guard engine?.suppressAUParameterFeedback == false else { return true }
        return unit?.setSongArrangement(arrangement) ?? false
    }

    // When host restores fullState, update engine asynchronously on main thread without deadlocks
    unit.stateRestored = { [weak engine] document in
        DispatchQueue.main.async { [weak engine] in
            guard let engine else { return }
            engine.suppressAUParameterFeedback = true
            defer { engine.suppressAUParameterFeedback = false }
            engine.controller.withPatternLaunchBatch { try? engine.restoreSong(document, preservingHostTransport: true) }
        }
    }
    
    // Hook up pattern / drum kit changes from UI to update the song document in RackAudioUnit
    let syncSongToUnit = { [weak engine, weak unit] in
        guard let engine, let unit else { return }
        unit.updateSongDocument(engine.songDocument(title: engine.documentTitle))
    }
    
    engine.onPCFConfigurationChanged = { [weak engine, weak unit] configuration in
        guard let engine, let unit else { return }
        unit.updateSongDocument(engine.songDocument(title: engine.documentTitle, pcfConfiguration: configuration))
    }
    let prev1Sel = engine.synth1State.onSelectionChanged
    engine.synth1State.onSelectionChanged = { prev1Sel?(); syncSongToUnit() }
    let prev1Slots = engine.synth1State.onPatternSlotsChanged
    engine.synth1State.onPatternSlotsChanged = { prev1Slots?($0); syncSongToUnit() }
    
    let prev2Sel = engine.synth2State.onSelectionChanged
    engine.synth2State.onSelectionChanged = { prev2Sel?(); syncSongToUnit() }
    let prev2Slots = engine.synth2State.onPatternSlotsChanged
    engine.synth2State.onPatternSlotsChanged = { prev2Slots?($0); syncSongToUnit() }
    
    let prev808Sel = engine.tr808State.onSelectionChanged
    engine.tr808State.onSelectionChanged = { prev808Sel?(); syncSongToUnit() }
    let prev808Slots = engine.tr808State.onPatternSlotsChanged
    engine.tr808State.onPatternSlotsChanged = { prev808Slots?($0); syncSongToUnit() }
    
    let prev909Sel = engine.tr909State.onSelectionChanged
    engine.tr909State.onSelectionChanged = { prev909Sel?(); syncSongToUnit() }
    let prev909Slots = engine.tr909State.onPatternSlotsChanged
    engine.tr909State.onPatternSlotsChanged = { prev909Slots?($0); syncSongToUnit() }

    engine.synchronizeAudioUnitParameters()
    unit.updateSongDocument(engine.songDocument(title: engine.documentTitle))
    return engine
}

extension AudioEngine {
    func synchronizeAudioUnitParameters() {
        guard let au = audioUnitHost else { return }
        suppressAUParameterFeedback = true
        defer { suppressAUParameterFeedback = false }
        controller.withParameterSource(.playback) {
        if au.parameterValue(.mixerEnabled)<0.5 { restoreMixer(nil) }
        else {
            var mixer=MixerConfiguration()
            for id in ParameterID.mixerMixIDs { mixer.setParameter(id,value:au.parameterValue(id)) }
            restoreMixer(mixer)
        }
        for binding in parameterBindings() {
            let value = au.parameterValue(binding.id)
            if abs(binding.read() - value) > 0.00001 { binding.write(value) }
        }
        var pcf = fxState.pcfConfiguration
        for id in ParameterID.customPCFIDs { pcf.setParameter(id, value: au.parameterValue(id)) }
        if pcf != fxState.pcfConfiguration { fxState.pcfConfiguration = pcf }
        let ids: [[ParameterID]] = [[.s1Engine,.s1Attack,.s1Release,.s1Sustain,.s1Shape,.s1Spread,.s1Motion], [.s2Engine,.s2Attack,.s2Release,.s2Sustain,.s2Shape,.s2Spread,.s2Motion]]
        for (i,state) in [synth1State,synth2State].enumerated() {
            var patch = state.synthPatch
            patch.kind = SynthEngineKind(rawValue: Int(au.parameterValue(ids[i][0]))) ?? .tb303
            patch.attack = au.parameterValue(ids[i][1]); patch.release = au.parameterValue(ids[i][2]); patch.sustain = au.parameterValue(ids[i][3])
            patch.shape = au.parameterValue(ids[i][4]); patch.spread = au.parameterValue(ids[i][5]); patch.motion = au.parameterValue(ids[i][6])
            if patch != state.synthPatch { state.synthPatch = patch }
        }
        }
    }
}

@MainActor struct AudioUnitRackView: View {
    @StateObject var engine: AudioEngine
    let unit: RackAudioUnit
    @StateObject private var learn = RackMIDILearnSession()
    @State private var lastSourceRequestID: UInt64?
    @State private var drumEditorTarget: Int? = 2
    @State private var target = 0
    @State private var canvasHeight: CGFloat = 1140
    @AppStorage("rackReferenceZoomMode") private var zoomMode: String = "fit"
    
    var body: some View {
        GeometryReader { geometry in
            let scale = RackDesignLayout.effectiveScale(mode: zoomMode, available: geometry.size, contentHeight: canvasHeight)
            ScrollViewReader { proxy in
                ScrollView([.horizontal, .vertical]) {
                    designCanvas.id("rackTop").frame(width: RackDesignLayout.width)
                        .scaleEffect(scale, anchor: .topLeading)
                        .frame(width: RackDesignLayout.width * scale, height: canvasHeight * scale, alignment: .topLeading)
                        .frame(minWidth: geometry.size.width, minHeight: geometry.size.height, alignment: .top)
                }
                .background(Color(white: 0.05))
                .scrollIndicators(.automatic)
                .onAppear { DispatchQueue.main.async { proxy.scrollTo("rackTop", anchor: .top) } }
                    .onReceive(engine.songState.$sourceEditorRequest.compactMap { $0 }) { request in
                        guard lastSourceRequestID != request.requestID else { return }
                        lastSourceRequestID = request.requestID
                        if request.unit >= 2 { drumEditorTarget = request.unit }
                        // Allow the requested editor and the measured rack height to lay out first.
                        DispatchQueue.main.async {
                            DispatchQueue.main.async {
                                guard engine.songState.sourceEditorRequest?.requestID == request.requestID else { return }
                                proxy.scrollTo(request.anchorID, anchor: .top)
                            }
                        }
                    }
            }
        }
        .environmentObject(learn)
        .preferredColorScheme(.dark)
        .onAppear { target = unit.midiTarget }
    }

    private var designCanvas: some View {
        VStack(spacing: 0) {
            // AU Control bar
            HStack(spacing: 12) {
                Text("AUv3 · v1.3.2").font(.system(size: 10, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(RackDesign.cyan.opacity(0.2))
                    .foregroundColor(RackDesign.cyan)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                
                Picker("MIDI-Ziel", selection: $target) {
                    Text("Synth 1 (CH 1)").tag(0)
                    Text("Synth 2 (CH 2)").tag(1)
                    Text("TR-808 (CH 3)").tag(2)
                    Text("TR-909 (CH 4)").tag(3)
                }
                .pickerStyle(.segmented)
                .frame(width: 380)
                .onChange(of: target) { unit.midiTarget = $0 }
                
                Spacer(minLength: 12)
                
                Button("PLAY") { engine.startPlayback() }.buttonStyle(RackButtonStyle(compact: true))
                Button("STOP") { engine.stopPlayback() }.buttonStyle(RackButtonStyle(compact: true))
                Button("Panic") { engine.controller.livePanic() }.buttonStyle(RackButtonStyle(compact: true))
            }
            .padding(.horizontal, 16).padding(.vertical, 5)
            .background(Color(white: 0.12))
            
            RackReferenceHeader(engine: engine, zoomMode: $zoomMode).zIndex(10)
            SongArrangementPanel(engine: engine)
            SongAutomationPanel(state: engine.automationState)
            RackMixerPanel(engine:engine)
            
            HStack(alignment: .top, spacing: 6) {
                VStack(spacing: 4) {
                    RackSynthPanel(engine: engine, state: engine.synth1State, playback: engine.playbackIndicators[0], initiallyExpanded: true)
                    RackSynthPanel(engine: engine, state: engine.synth2State, playback: engine.playbackIndicators[1])
                    HStack(spacing: 6) {
                        Rack808Panel(engine: engine, editorTarget: $drumEditorTarget).frame(width: 672)
                        Rack909Panel(engine: engine, editorTarget: $drumEditorTarget).frame(width: 554)
                    }
                    if let target = drumEditorTarget {
                        Group {
                            if target == 2 {
                                DrumGridEditor(state808: engine.tr808State, playback: engine.playbackIndicators[2], audition: { engine.controller.liveNoteOn(unit: 2, note: $0, velocity: 0.8) }, columnWidth: 72, target: $drumEditorTarget)
                            } else {
                                DrumGridEditor(state909: engine.tr909State, playback: engine.playbackIndicators[3], audition: { engine.controller.liveNoteOn(unit: 3, note: $0, velocity: 0.8) }, columnWidth: 72, target: $drumEditorTarget)
                            }
                        }.id(SongSourceEditorRequest.anchorID(for: target)).modifier(RackPanelSurface())
                    }
                }.frame(width: RackDesignLayout.instrumentsWidth)

                RackEffectsHost(engine: engine)
            }
            .padding(.horizontal, 24).padding(.top, 4).padding(.bottom, 8)
            .background {
                HStack(spacing: 0) {
                    WoodCheekView(width: 20, isLeft: true)
                    Color(white: 0.045)
                    WoodCheekView(width: 20, isLeft: false)
                }.allowsHitTesting(false)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(GeometryReader { content in Color.clear.preference(key: AURackHeightPreference.self, value: content.size.height) })
        .onPreferenceChange(AURackHeightPreference.self) { if abs(canvasHeight - $0) > 0.5 { canvasHeight = $0 } }
    }
}

private struct AURackHeightPreference: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
