import SwiftUI
import Combine
import RedbirdCore

@MainActor struct RackSynthPanel: View {
    let engine: AudioEngine
    let state: TB303State
    let playback: PlaybackIndicator
    @StateObject private var presentation: RackPresentationObserver
    @State private var expanded: Bool
    @State private var stepPage = 0
    @AppStorage("rackSynth1EditorHeight") private var synth1EditorHeight: Double = Double(RackDesignLayout.pianoHeight)
    @AppStorage("rackSynth2EditorHeight") private var synth2EditorHeight: Double = Double(RackDesignLayout.pianoHeight)
    init(engine: AudioEngine, state: TB303State, playback: PlaybackIndicator, initiallyExpanded: Bool = false, initiallyScopeEnabled: Bool = false) {
        self.engine = engine; self.state = state; self.playback = playback
        _presentation = StateObject(wrappedValue: RackPresentationObserver.bass(state))
        _expanded = State(initialValue: initiallyExpanded)
        _scopeEnabled = State(initialValue: initiallyScopeEnabled)
    }
    private var unit: Int { state.unitId - 1 }
    @State private var scopeEnabled = false
    private var editorHeightBinding: Binding<CGFloat> {
        Binding(
            get: { CGFloat(state.unitId == 1 ? synth1EditorHeight : synth2EditorHeight) },
            set: { val in
                let clamped = max(RackDesignLayout.minPianoHeight, min(RackDesignLayout.maxPianoHeight, val))
                if state.unitId == 1 { synth1EditorHeight = Double(clamped) }
                else { synth2EditorHeight = Double(clamped) }
            }
        )
    }
    private var currentEditorHeight: CGFloat { editorHeightBinding.wrappedValue }
    var body: some View {
        let _ = presentation
        HStack(alignment: .top, spacing: 1) {
            RackPatternRail(title: "SYNTH \(state.unitId)", bank: state.controlBinding(\.selectedBank), pattern: state.controlBinding(\.selectedPatternInBank), length: Binding(get: { state.displayedStepCount }, set: { state.resizeCurrentPattern(steps: $0, bpm: engine.clock.bpm) }), editorTitle: "Piano", editorActive: expanded, toggleEditor: { expanded.toggle() },
                randomize: { state.randomizeCurrentPattern() }, clear: { state.clearCurrentPattern() }, copy: { PatternClipboard.shared.copy(state.currentPattern) }, paste: { if let pattern = PatternClipboard.shared.copiedTB303 { state.currentPattern = pattern } }, load: { engine.openPattern(unit: unit) }, save: { engine.savePattern(unit: unit) }, condensed: !expanded)
                .frame(height: RackDesignLayout.synthPanelHeight(expanded: expanded, editorHeight: currentEditorHeight))
            VStack(spacing: 0) {
                header
                if expanded {
                    VStack(spacing: 0) {
                        SynthPatternEditorHost(engine: engine, state: state, playback: playback, columnWidth: 62, editorHeight: currentEditorHeight - 8, onClose: { expanded = false })
                            .frame(height: currentEditorHeight - 8)
                        EditorResizeHandle(height: editorHeightBinding)
                    }
                } else {
                    Rectangle().fill(LinearGradient(colors: [Color(white: 0.29), Color(white: 0.2)], startPoint: .top, endPoint: .bottom)).frame(height: 28)
                        .overlay {
                            HStack(spacing: 5) {
                                if state.currentPattern.mode == .pattern {
                                    CompactStepPagePicker(page: $stepPage).frame(width: 220)
                                    ForEach(0..<16, id: \.self) { local in
                                        let index = stepPage * 16 + local
                                        Button {
                                            state.editStepIndex = index
                                            let step = state.currentPattern.steps[index]
                                            if !step.isRest { engine.previewNote(unit: state.unitId, midiNote: step.midiNoteNumber) }
                                        } label: {
                                            Text("\(index + 1)").font(.system(size: 9, weight: .semibold))
                                                .frame(width: 26, height: 18)
                                                .background(state.editStepIndex == index ? RackDesign.orange : Color(white: 0.15))
                                                .clipShape(RoundedRectangle(cornerRadius: 2))
                                        }.buttonStyle(.plain).disabled(index >= state.currentPattern.stepCount)
                                            .accessibilityLabel("Synth \(state.unitId) Step \(index + 1)")
                                    }
                                } else {
                                    Text("Free · \(state.displayedStepCount) Steps").font(.system(size: 10))
                                }
                                Spacer(minLength: 0)
                                Button { expanded = true } label: { Image(systemName: "pianokeys").font(.system(size: 12)).padding(.horizontal, 16) }
                                    .buttonStyle(.plain).accessibilityLabel("Synth \(state.unitId) Piano Roll öffnen")
                            }.padding(.horizontal, 8)
                        }
                }
            }
            .frame(width: RackDesignLayout.instrumentsWidth - RackDesignLayout.patternRailWidth - 1)
        }
        .frame(width: RackDesignLayout.instrumentsWidth, height: RackDesignLayout.synthPanelHeight(expanded: expanded, editorHeight: currentEditorHeight))
        .modifier(RackPanelSurface())
    }
    private var header: some View {
        let kind = state.effectiveEngineKind
        let palette = RackSynthCatalog.palette(kind: kind)
        let controls = RackSynthCatalog.controls(kind: kind, unit: unit)
        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        SynthEngineSelector(state: state, kind: state.engineKind, large: true)
                        Text("Pattern-Engine").font(.system(size: 10, weight: .semibold))
                        RackPopupMenu(state.currentPattern.engineOverride?.title ?? "Spur-Engine verwenden", width: 200,
                            items: [RackPopupItem("Spur-Engine verwenden") { state.currentPattern.engineOverride = nil }] + SynthEngineKind.allCases.map { kind in
                                RackPopupItem(kind.title) { state.currentPattern.engineOverride = kind }
                            })
                            .accessibilityLabel("Pattern-Engine Synth \(state.unitId)")
                        Text(state.activeEngineText).font(.system(size: 11, weight: .bold)).lineLimit(1)
                        Text(state.pendingEngineText ?? " ").font(.system(size: 10)).lineLimit(1)
                    }
                    RackKnob(
                        "ENG PEGEL",
                        value: Binding(
                            get: { (engine.engineTrim(kind) + 12) / 24 },
                            set: { engine.setEngineTrim(kind, db: $0 * 24 - 12) }
                        ),
                        publisher: engine.engineTrimsSubject
                            .combineLatest(state.$effectiveEngineKind)
                            .map { trims, activeKind in
                                ((trims.indices.contains(activeKind.rawValue) ? trims[activeKind.rawValue] : 0) + 12) / 24
                            }
                            .removeDuplicates()
                            .eraseToAnyPublisher(),
                        diameter: 36,
                        tint: palette.accent,
                        dark: palette.dark,
                        defaultValue: 0.5,
                        formatter: { String(format: "%+.1f dB", $0 * 24 - 12) },
                        accessibilityTitle: "\(kind.title) Engine-Pegel"
                    )
                    .id(kind)
                    .frame(width: 72)
                    .help("Lautstärkeabgleich für die aktive Engine (\(kind.title), -12 dB bis +12 dB)")
                }
                HStack(spacing: 8) {
                    Button(scopeEnabled ? "Scope an" : "Scope aus") { scopeEnabled.toggle() }
                        .buttonStyle(RackButtonStyle(selected: scopeEnabled, tint: palette.accent, compact: true, height: 23))
                        .accessibilityLabel("Oszilloskop Synth \(state.unitId)")
                    ObservedSynthScope(engine: engine, unit: unit, enabled: scopeEnabled)
                        .frame(width: 200, height: 35)
                        .accessibilityLabel("Linker Synthausgang vor Rack-Effekten")
                }.help("Linker Synthausgang nach Filter, Hüllkurve und Chorus, vor Rack-Effekten und Mixer. Etwa 40 ms; Min-/Max-Hülle.")
            }.padding(.leading, 20).frame(width: 315, alignment: .leading)
            VStack(spacing: 12) {
                controlRow(Array(controls.prefix(6)), kind: kind, palette: palette)
                if kind == .tb303 {
                    HStack(spacing: 12) {
                        Text("WAVEFORM").font(.system(size: 11, weight: .semibold))
                        Button("Saw") { state.waveform = .sawtooth }.buttonStyle(RackButtonStyle(selected: state.waveform == .sawtooth, tint: palette.accent, compact: true, height: 28))
                        Button("Square") { state.waveform = .square }.buttonStyle(RackButtonStyle(selected: state.waveform == .square, tint: palette.accent, compact: true, height: 28))
                    }.frame(height: 64)
                } else {
                    controlRow(Array(controls.dropFirst(6)), kind: kind, palette: palette)
                }
            }.frame(width: 480)
            RackMixerStrip(state: state, unit: unit)
        }
        .foregroundStyle(palette.foreground)
        .padding(.horizontal, 8).frame(height: RackDesignLayout.synthHeight)
        .background(LinearGradient(colors: [palette.surface.opacity(0.88), palette.surface], startPoint: .top, endPoint: .bottom))
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.black, lineWidth: 1))
    }
    private func controlRow(_ controls: [RackControlDescriptor<TB303State>], kind: SynthEngineKind, palette: RackSynthPalette) -> some View {
        HStack(spacing: 0) {
            ForEach(controls) { control in
                RackKnob(control.title, value: state.controlBinding(control.path), publisher: state[keyPath: control.publisher].eraseToAnyPublisher(), diameter: 43, tint: palette.accent, dark: palette.dark, defaultValue: control.defaultValue,
                    formatter: { RackSynthCatalog.formattedValue(kind: kind, parameter: control.id, value: $0) },
                    accessibilityTitle: MIDIParameterChoice.title(control.id.controlAddress!))
                    .midiLearnParameter(control.id).frame(width: 80)
            }
        }
    }
}

@MainActor struct EditorResizeHandle: View {
    @Binding var height: CGFloat
    @State private var dragStartHeight: CGFloat?
    @State private var isHovered = false
    
    var body: some View {
        ZStack {
            Rectangle()
                .fill(isHovered ? Color(white: 0.20) : Color(white: 0.11))
            
            HStack(spacing: 6) {
                Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
                Capsule()
                    .fill(isHovered ? RackDesign.amber : Color(white: 0.45))
                    .frame(width: 38, height: 3)
                Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
            }
            .padding(.horizontal, 16)
        }
        .frame(height: 8)
        .contentShape(Rectangle())
        .onHover { inside in
            isHovered = inside
            if inside {
                NSCursor.resizeUpDown.push()
            } else {
                NSCursor.pop()
            }
        }
        .gesture(
            DragGesture(minimumDistance: 1)
                .onChanged { g in
                    if dragStartHeight == nil {
                        dragStartHeight = height
                    }
                    if let start = dragStartHeight {
                        let newHeight = max(RackDesignLayout.minPianoHeight, min(RackDesignLayout.maxPianoHeight, start + g.translation.height))
                        height = newHeight
                    }
                }
                .onEnded { _ in
                    dragStartHeight = nil
                }
        )
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                height = RackDesignLayout.pianoHeight
            }
        )
        .help("Ziehen zum Vergrößern/Verkleinern · Doppelklick für Standardhöhe")
    }
}
