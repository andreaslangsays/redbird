import SwiftUI
import AppKit
import Combine
import RedbirdCore

@MainActor struct RackSynthPanel: View {
    let engine: AudioEngine
    let state: TB303State
    let playback: PlaybackIndicator
    @StateObject private var presentation: RackPresentationObserver
    @State private var lastSourceRequestID: UInt64?
    @State private var expanded: Bool
    @State private var stepPage = 0
    @State private var editorHeight: CGFloat
    init(engine: AudioEngine, state: TB303State, playback: PlaybackIndicator, initiallyExpanded: Bool = false, initiallyScopeEnabled: Bool = false) {
        self.engine = engine; self.state = state; self.playback = playback
        _presentation = StateObject(wrappedValue: RackPresentationObserver.bass(state))
        _expanded = State(initialValue: initiallyExpanded)
        _scopeEnabled = State(initialValue: initiallyScopeEnabled)
        let key = state.unitId == 1 ? "rackSynth1EditorHeight" : "rackSynth2EditorHeight"
        let saved = UserDefaults.standard.object(forKey: key) as? Double ?? Double(RackDesignLayout.pianoHeight)
        _editorHeight = State(initialValue: max(RackDesignLayout.minPianoHeight, CGFloat(saved)))
    }
    private var unit: Int { state.unitId - 1 }
    @State private var scopeEnabled = false
    private var editorHeightBinding: Binding<CGFloat> {
        Binding(
            get: { max(RackDesignLayout.minPianoHeight, editorHeight) },
            set: { val in
                let clamped = max(RackDesignLayout.minPianoHeight, min(RackDesignLayout.maxPianoHeight, val))
                if abs(editorHeight - clamped) > 0.5 {
                    editorHeight = clamped
                    let key = state.unitId == 1 ? "rackSynth1EditorHeight" : "rackSynth2EditorHeight"
                    UserDefaults.standard.set(Double(clamped), forKey: key)
                }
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
                        SynthPatternEditorHost(engine: engine, state: state, playback: playback, columnWidth: 62, editorHeight: currentEditorHeight - 10, onClose: { expanded = false })
                            .frame(height: currentEditorHeight - 10)
                            .id(SongSourceEditorRequest.anchorID(for: unit))
                        EditorResizeHandle(height: editorHeightBinding)
                    }
                } else {
                    Rectangle().fill(LinearGradient(colors: [Color(white: 0.29), Color(white: 0.2)], startPoint: .top, endPoint: .bottom)).frame(height: 24)
                        .overlay {
                            HStack(spacing: 5) {
                                if state.currentPattern.mode == .pattern {
                                    CompactStepPagePicker(page: $stepPage).frame(width: 220)
                                    ForEach(0..<16, id: \.self) { local in
                                        let index = stepPage * 16 + local
                                        let step = state.currentPattern.steps[index]
                                        Button {
                                            state.editStepIndex = index
                                            if !step.isRest { engine.previewNote(unit: state.unitId, midiNote: step.midiNoteNumber) }
                                        } label: {
                                            ZStack(alignment: .topTrailing) {
                                                Text("\(index + 1)").font(.system(size: 9, weight: .semibold))
                                                    .frame(width: 26, height: 18)
                                                    .background(state.editStepIndex == index ? RackDesign.orange : Color(white: 0.15))
                                                    .clipShape(RoundedRectangle(cornerRadius: 2))
                                                HStack(spacing: 1.5) {
                                                    if step.isAccent {
                                                        Circle().fill(Color.orange).frame(width: 3.5, height: 3.5)
                                                    }
                                                    if step.isSlide {
                                                        Circle().fill(RackDesign.amber).frame(width: 3.5, height: 3.5)
                                                    }
                                                }
                                                .padding(1.5)
                                            }
                                        }.buttonStyle(.plain).disabled(index >= state.currentPattern.stepCount)
                                            .accessibilityLabel("Synth \(state.unitId) Step \(index + 1)")
                                    }
                                    HStack(spacing: 3) {
                                        Button {
                                            state.toggleAccentForCurrentStep()
                                        } label: {
                                            HStack(spacing: 2) {
                                                Circle().fill(state.currentEditStep.isAccent ? RackDesign.orange : Color(white: 0.3)).frame(width: 4, height: 4)
                                                Text("ACC").font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                            }
                                            .padding(.horizontal, 5).frame(height: 18)
                                            .background(state.currentEditStep.isAccent ? RackDesign.orange.opacity(0.3) : Color(white: 0.15))
                                            .clipShape(RoundedRectangle(cornerRadius: 2))
                                            .overlay(RoundedRectangle(cornerRadius: 2).stroke(state.currentEditStep.isAccent ? RackDesign.orange : Color.black.opacity(0.6), lineWidth: 0.8))
                                        }
                                        .buttonStyle(.plain)
                                        .help("Accent für aktuellen Step \(state.editStepIndex + 1) umschalten")
                                        
                                        Button {
                                            state.toggleSlideForCurrentStep()
                                        } label: {
                                            HStack(spacing: 2) {
                                                Circle().fill(state.currentEditStep.isSlide ? RackDesign.amber : Color(white: 0.3)).frame(width: 4, height: 4)
                                                Text("SLI").font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                            }
                                            .padding(.horizontal, 5).frame(height: 18)
                                            .background(state.currentEditStep.isSlide ? RackDesign.amber.opacity(0.3) : Color(white: 0.15))
                                            .clipShape(RoundedRectangle(cornerRadius: 2))
                                            .overlay(RoundedRectangle(cornerRadius: 2).stroke(state.currentEditStep.isSlide ? RackDesign.amber : Color.black.opacity(0.6), lineWidth: 0.8))
                                        }
                                        .buttonStyle(.plain)
                                        .help("Slide für aktuellen Step \(state.editStepIndex + 1) umschalten")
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
        .transaction { $0.animation = nil }
        .modifier(RackPanelSurface())
        .onReceive(engine.songState.$sourceEditorRequest.compactMap { $0 }.filter { $0.unit == unit }) { request in
            guard lastSourceRequestID != request.requestID else { return }
            lastSourceRequestID = request.requestID
            expanded = true
        }
    }
    private var header: some View {
        let kind = state.effectiveEngineKind
        let palette = RackSynthCatalog.palette(kind: kind)
        let controls = RackSynthCatalog.controls(kind: kind, unit: unit)
        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        SynthEngineSelector(state: state, kind: state.engineKind, large: true)
                        Text("Pattern-Engine").font(.system(size: 9.5, weight: .semibold))
                        RackPopupMenu(state.currentPattern.engineOverride?.title ?? "Spur-Engine verwenden", width: 200,
                            items: [RackPopupItem("Spur-Engine verwenden") { state.currentPattern.engineOverride = nil }] + SynthEngineKind.allCases.map { kind in
                                RackPopupItem(kind.title) { state.currentPattern.engineOverride = kind }
                            })
                            .accessibilityLabel("Pattern-Engine Synth \(state.unitId)")
                        Text(state.activeEngineText).font(.system(size: 10, weight: .bold)).lineLimit(1)
                        Text(state.pendingEngineText ?? " ").font(.system(size: 9.5)).lineLimit(1)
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
                        diameter: 34,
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
                        .buttonStyle(RackButtonStyle(selected: scopeEnabled, tint: palette.accent, compact: true, height: 21))
                        .accessibilityLabel("Oszilloskop Synth \(state.unitId)")
                    ObservedSynthScope(engine: engine, unit: unit, enabled: scopeEnabled)
                        .frame(width: 200, height: 28)
                        .accessibilityLabel("Linker Synthausgang vor Rack-Effekten")
                }.help("Linker Synthausgang nach Filter, Hüllkurve und Chorus, vor Rack-Effekten und Mixer. Etwa 40 ms; Min-/Max-Hülle.")
            }.padding(.leading, 20).frame(width: 315, alignment: .leading)
            VStack(spacing: 6) {
                controlRow(Array(controls.prefix(6)), kind: kind, palette: palette)
                if kind == .tb303 {
                    HStack(spacing: 12) {
                        Text("WAVEFORM").font(.system(size: 11, weight: .semibold))
                        Button("Saw") { state.waveform = .sawtooth }.buttonStyle(RackButtonStyle(selected: state.waveform == .sawtooth, tint: palette.accent, compact: true, height: 24))
                        Button("Square") { state.waveform = .square }.buttonStyle(RackButtonStyle(selected: state.waveform == .square, tint: palette.accent, compact: true, height: 24))
                    }.frame(height: 48)
                } else {
                    controlRow(Array(controls.dropFirst(6)), kind: kind, palette: palette)
                }
            }.frame(width: 480)
            RackMixerStrip(state: state, solo: engine.soloState, unit: unit, fxState: engine.fxState)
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
                RackKnob(control.title, value: state.controlBinding(control.path), publisher: state[keyPath: control.publisher].eraseToAnyPublisher(), diameter: 38, tint: palette.accent, dark: palette.dark, defaultValue: control.defaultValue,
                    formatter: { RackSynthCatalog.formattedValue(kind: kind, parameter: control.id, value: $0) },
                    accessibilityTitle: "\(kind.title) \(state.unitId) · \(control.title)")
                    .midiLearnParameter(control.id).frame(width: 80)
            }
        }
    }
}

@MainActor struct EditorResizeHandle: View {
    @Binding var height: CGFloat
    
    var body: some View {
        EditorResizeHandleRepresentable(height: $height)
            .frame(height: 10)
            .help("Ziehen zum Vergrößern/Verkleinern · Doppelklick für Standardhöhe (\(Int(RackDesignLayout.pianoHeight)) pt) · Rechtsklick für Voreinstellungen")
    }
}

@MainActor private struct EditorResizeHandleRepresentable: NSViewRepresentable {
    @Binding var height: CGFloat
    
    func makeNSView(context: Context) -> EditorResizeHandleNSView {
        let view = EditorResizeHandleNSView()
        view.heightGetter = { height }
        view.onHeightChange = { newH in height = newH }
        view.onReset = { height = RackDesignLayout.pianoHeight }
        return view
    }
    
    func updateNSView(_ nsView: EditorResizeHandleNSView, context: Context) {
        nsView.heightGetter = { height }
        nsView.onHeightChange = { newH in height = newH }
        nsView.onReset = { height = RackDesignLayout.pianoHeight }
    }
}

@MainActor private final class EditorResizeHandleNSView: NSView {
    var heightGetter: (() -> CGFloat)?
    var onHeightChange: ((CGFloat) -> Void)?
    var onReset: (() -> Void)?
    
    private var isHovered = false
    private var isDragging = false
    private var dragStartScreenY: CGFloat?
    private var dragStartHeight: CGFloat = RackDesignLayout.pianoHeight
    private var trackingArea: NSTrackingArea?
    
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let options: NSTrackingArea.Options = [.mouseEnteredAndExited, .activeInActiveApp, .cursorUpdate]
        let newArea = NSTrackingArea(rect: bounds, options: options, owner: self, userInfo: nil)
        addTrackingArea(newArea)
        trackingArea = newArea
    }
    
    override func cursorUpdate(with event: NSEvent) {
        NSCursor.resizeUpDown.set()
    }
    
    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        NSCursor.resizeUpDown.set()
        needsDisplay = true
    }
    
    override func mouseExited(with event: NSEvent) {
        if !isDragging {
            isHovered = false
            needsDisplay = true
        }
    }
    
    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .resizeUpDown)
    }
    
    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onReset?()
            return
        }
        
        isDragging = true
        isHovered = true
        dragStartHeight = heightGetter?() ?? RackDesignLayout.pianoHeight
        dragStartScreenY = NSEvent.mouseLocation.y
        NSCursor.resizeUpDown.set()
        needsDisplay = true
    }
    
    override func mouseDragged(with event: NSEvent) {
        guard isDragging, let startScreenY = dragStartScreenY else { return }
        
        let currentScreenY = NSEvent.mouseLocation.y
        // On macOS screens, screen Y is 0 at the bottom and increases upwards.
        // Dragging DOWNWARDS towards the floor decreases mouseLocation.y.
        // Therefore, (startScreenY - currentScreenY) is positive when dragging downwards.
        let screenDeltaY = startScreenY - currentScreenY
        
        // Calculate canvas scale factor if view or window has a scale transform:
        var scale: CGFloat = 1.0
        if let window = self.window {
            let p0 = convert(NSPoint.zero, to: nil)
            let p1 = convert(NSPoint(x: 0, y: 100), to: nil)
            let windowDistance = abs(p1.y - p0.y)
            let screenDistance = window.convertPoint(toScreen: NSPoint(x: 0, y: windowDistance)).y - window.convertPoint(toScreen: NSPoint(x: 0, y: 0)).y
            let effectiveDistance = abs(screenDistance)
            if effectiveDistance > 0.001 {
                scale = effectiveDistance / 100.0
            }
        }
        
        let unscaledDelta = screenDeltaY / scale
        let targetHeight = max(RackDesignLayout.minPianoHeight, min(RackDesignLayout.maxPianoHeight, dragStartHeight + unscaledDelta))
        onHeightChange?(targetHeight)
    }
    
    override func mouseUp(with event: NSEvent) {
        isDragging = false
        dragStartScreenY = nil
        let mouseInBounds = bounds.contains(convert(event.locationInWindow, from: nil))
        isHovered = mouseInBounds
        needsDisplay = true
    }
    
    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu(title: "Editorhöhe")
        menu.addItem(NSMenuItem(title: "Standardhöhe (\(Int(RackDesignLayout.pianoHeight)) pt)", action: #selector(menuSetStandard), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Mittel (360 pt · ca. 3 Oktaven)", action: #selector(menuSetMedium), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Groß (520 pt · ca. 4 Oktaven)", action: #selector(menuSetLarge), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Maximum (720 pt · alle 5–6 Oktaven)", action: #selector(menuSetMax), keyEquivalent: ""))
        for item in menu.items { item.target = self }
        return menu
    }
    
    @objc private func menuSetStandard() {
        onReset?()
    }
    
    @objc private func menuSetMedium() {
        onHeightChange?(360)
    }
    
    @objc private func menuSetLarge() {
        onHeightChange?(520)
    }
    
    @objc private func menuSetMax() {
        onHeightChange?(RackDesignLayout.maxPianoHeight)
    }
    
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        
        // Background bar
        let isLit = isHovered || isDragging
        let bgColor = isLit ? NSColor(white: 0.20, alpha: 1.0) : NSColor(white: 0.10, alpha: 1.0)
        bgColor.setFill()
        bounds.fill()
        
        // Top highlight line
        NSColor(white: 1.0, alpha: 0.08).setFill()
        NSRect(x: 0, y: bounds.maxY - 1, width: bounds.width, height: 1).fill()
        
        // Subtle side divider lines
        let lineColor = NSColor(white: 1.0, alpha: 0.12)
        lineColor.setFill()
        let lineY = bounds.midY - 0.5
        NSRect(x: 16, y: lineY, width: bounds.width - 32, height: 1).fill()
        
        // Center handle pill
        let pillWidth: CGFloat = 46
        let pillHeight: CGFloat = 4
        let pillRect = NSRect(
            x: bounds.midX - pillWidth / 2,
            y: bounds.midY - pillHeight / 2,
            width: pillWidth,
            height: pillHeight
        )
        let pillColor = isLit ? NSColor(calibratedRed: 1.0, green: 0.68, blue: 0.14, alpha: 1.0) : NSColor(white: 0.45, alpha: 1.0)
        pillColor.setFill()
        let path = NSBezierPath(roundedRect: pillRect, xRadius: 2, yRadius: 2)
        path.fill()
    }
}
