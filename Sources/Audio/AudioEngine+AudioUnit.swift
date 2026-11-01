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
    @State private var leftColumnHeight: CGFloat = 958
    @State private var rightColumnHeight: CGFloat = 824
    @AppStorage("rackReferenceZoomMode") private var zoomMode: String = "fit"
    @AppStorage("rackAUTwoColumnLayout") private var twoColumnLayout: Bool = false
    @AppStorage("rackAUColumnLayoutMode") private var columnLayoutMode: String = "auto"

    private func resolveTwoColumns(for width: CGFloat) -> Bool {
        switch columnLayoutMode {
        case "two": return true
        case "one": return false
        default: return width >= 1600
        }
    }

    var body: some View {
        GeometryReader { geometry in
            let isTwoColumns = resolveTwoColumns(for: geometry.size.width)
            let activeCanvasWidth = RackDesignLayout.canvasWidth(twoColumns: isTwoColumns)
            let contentColumnsHeight = isTwoColumns
                ? max(leftColumnHeight, rightColumnHeight)
                : (leftColumnHeight + rightColumnHeight)
            let headerH = isTwoColumns ? RackDesignLayout.twoColumnHeaderHeight : RackDesignLayout.headerHeight
            let baseCanvasHeight = 34 + headerH + contentColumnsHeight
            let scale = RackDesignLayout.effectiveScale(
                mode: zoomMode,
                available: geometry.size,
                contentHeight: baseCanvasHeight,
                contentWidth: activeCanvasWidth,
                twoColumns: isTwoColumns
            )
            let availableUnscaledHeight = geometry.size.height / max(0.01, scale)
            let effectiveCanvasHeight = max(baseCanvasHeight, availableUnscaledHeight)

            ScrollViewReader { proxy in
                ScrollView([.horizontal, .vertical]) {
                    ZStack(alignment: .topLeading) {
                        rackChassisBackground(twoColumns: isTwoColumns, headerHeight: 34 + headerH, minHeight: effectiveCanvasHeight - (34 + headerH))
                        designCanvas(isTwoColumns: isTwoColumns, activeWidth: activeCanvasWidth)
                    }
                    .id("rackTop")
                    .fixedSize()
                    .scaleEffect(scale, anchor: .topLeading)
                    .frame(width: activeCanvasWidth * scale, height: effectiveCanvasHeight * scale, alignment: .topLeading)
                    .frame(minWidth: geometry.size.width, minHeight: geometry.size.height, alignment: .top)
                }
                .background(Color(white: 0.045))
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

    @ViewBuilder
    private func rackChassisBackground(twoColumns: Bool, headerHeight: CGFloat, minHeight: CGFloat) -> some View {
        if twoColumns {
            HStack(spacing: RackDesignLayout.columnSpacing) {
                HStack(spacing: 0) {
                    WoodCheekView(width: 20, isLeft: true)
                    Color(white: 0.045)
                    WoodCheekView(width: 20, isLeft: false)
                }
                .frame(width: RackDesignLayout.width, height: minHeight)

                HStack(spacing: 0) {
                    WoodCheekView(width: 20, isLeft: true)
                    Color(white: 0.045)
                    WoodCheekView(width: 20, isLeft: false)
                }
                .frame(width: RackDesignLayout.width, height: minHeight)
            }
            .offset(y: headerHeight)
            .allowsHitTesting(false)
        } else {
            HStack(spacing: 0) {
                WoodCheekView(width: 20, isLeft: true)
                Color(white: 0.045)
                WoodCheekView(width: 20, isLeft: false)
            }
            .frame(width: RackDesignLayout.width, height: minHeight)
            .offset(y: headerHeight)
            .allowsHitTesting(false)
        }
    }

    private func designCanvas(isTwoColumns: Bool, activeWidth: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // AU Control bar
            HStack(spacing: 12) {
                Text("AUv3 · v1.4.0").font(.system(size: 10, weight: .bold, design: .monospaced))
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
            .frame(width: activeWidth)
            .background(Color(white: 0.12))
            
            RackReferenceHeader(
                engine: engine,
                zoomMode: $zoomMode,
                layoutMode: $columnLayoutMode,
                isTwoColumnsOverride: isTwoColumns
            ).zIndex(10)
            RackColumnsLayout(twoColumns: isTwoColumns) {
                RackLeftColumnHost(engine: engine).equatable()
                RackRightColumnHost(engine: engine).equatable()
            }
        }
        .transaction { $0.animation = nil }
        .onPreferenceChange(RackLeftHeightPreference.self) { if abs(leftColumnHeight - $0) > 1.0 { leftColumnHeight = $0 } }
        .onPreferenceChange(RackRightHeightPreference.self) { if abs(rightColumnHeight - $0) > 1.0 { rightColumnHeight = $0 } }
    }
}
