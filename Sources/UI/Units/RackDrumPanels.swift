import SwiftUI
import AppKit
import RedbirdCore

@MainActor struct Rack808Panel: View {
    let engine: AudioEngine
    @Binding var editorTarget: Int?
    private var state: TR808State { engine.tr808State }
    @StateObject private var presentation: RackPresentationObserver
    init(engine: AudioEngine, editorTarget: Binding<Int?>) {
        self.engine = engine; _editorTarget = editorTarget
        _presentation = StateObject(wrappedValue: RackPresentationObserver.drums808(engine.tr808State))
    }
    var body: some View {
        let _ = presentation
        RackDrumMachine(state: state, engine: engine, title: "Drum 1", unit: 2, channels: RackDrumCatalog.channels808, playback: engine.playbackIndicators[2], selected: state.controlBinding(\.selectedInstrument),
            stepValues: state.currentPattern.steps[state.selectedInstrument].map { $0 ? 1 : 0 }, length: state.currentPattern.stepCount,
            stepAction: { state.toggleStepForSelectedInstrument(step: $0) },
            setStepAction: { step, val in state.setStepForSelectedInstrument(step: step, on: val > 0) },
            channelTitle: channelTitle, variant: variant,
            audition: { if $0 > 0 { engine.controller.liveNoteOn(unit: 2, note: $0, velocity: 0.8) } },
            headerAccessory: {
                RackPopupMenu(engine.builtinModID(unit: 2).flatMap(BuiltinModCatalog.preset)?.name ?? "Werkssamples", width: 135,
                    items: [RackPopupItem("Werkssamples") { engine.openBuiltinMod(nil, unit: 2) }] + BuiltinModCatalog.presets.map { preset in
                        RackPopupItem(preset.name, id: preset.id) { engine.openBuiltinMod(preset, unit: 2) }
                    }).accessibilityLabel("Drum 1 Klangset")
            }) {
                RackPatternRail(title: "PATTERN", bank: state.controlBinding(\.selectedBank), pattern: state.controlBinding(\.selectedPatternInBank), length: Binding(get: { state.currentPattern.stepCount }, set: { state.currentPattern.stepCount = $0 }), editorTitle: "Raster", editorActive: editorTarget == 2,
                    toggleEditor: { editorTarget = editorTarget == 2 ? nil : 2 }, randomize: { PatternOperations.randomizeTR808(pattern: &state.currentPattern) }, clear: { state.clearCurrentPattern() },
                    copy: { PatternClipboard.shared.copy(state.currentPattern) }, paste: { if let pattern = PatternClipboard.shared.copiedTR808 { state.currentPattern = pattern } },
                    load: { engine.openPattern(unit: 2) }, save: { engine.savePattern(unit: 2) }, compact: true)
        }
    }
    private func channelTitle(_ index: Int) -> String {
        switch index {
        case 3: return state.ltIsConga ? "LC" : "LT"
        case 4: return state.mtIsConga ? "MC" : "MT"
        case 5: return state.htIsConga ? "HC" : "HT"
        case 6: return state.rsIsClaves ? "CL" : "RS"
        case 7: return state.cpIsMaracas ? "MA" : "CP"
        default: return RackDrumCatalog.channels808[index].title
        }
    }
    private func variant(_ index: Int) -> Binding<Bool>? {
        switch index {
        case 3: return state.controlBinding(\.ltIsConga)
        case 4: return state.controlBinding(\.mtIsConga)
        case 5: return state.controlBinding(\.htIsConga)
        case 6: return state.controlBinding(\.rsIsClaves)
        case 7: return state.controlBinding(\.cpIsMaracas)
        default: return nil
        }
    }
}

@MainActor struct Rack909Panel: View {
    let engine: AudioEngine
    @Binding var editorTarget: Int?
    private var state: TR909State { engine.tr909State }
    @StateObject private var presentation: RackPresentationObserver
    @State private var showsLinnEditor = false
    init(engine: AudioEngine, editorTarget: Binding<Int?>) {
        self.engine = engine; _editorTarget = editorTarget
        _presentation = StateObject(wrappedValue: RackPresentationObserver.drums909(engine.tr909State))
    }
    var body: some View {
        let _ = presentation
        let isLinn = state.engineKind.isLinn
        RackDrumMachine(state: state, engine: engine, title: isLinn ? state.engineKind.shortTitle : "Drum 2", unit: 3, channels: RackDrumCatalog.channels909, playback: engine.playbackIndicators[3], selected: state.controlBinding(\.selectedInstrument),
            stepValues: state.currentPattern.steps[state.selectedInstrument], length: state.currentPattern.stepCount,
            stepAction: { state.handleStepClick(step: $0, commandKey: NSEvent.modifierFlags.contains(.command), optionKey: NSEvent.modifierFlags.contains(.option)) },
            setStepAction: { step, val in state.setStepForSelectedInstrument(step: step, value: val) },
            channelTitle: { state.channelDisplayLabel(for: $0) }, variant: { _ in nil },
            audition: { if $0 > 0 { engine.controller.liveNoteOn(unit: 3, note: $0, velocity: 0.8) } }, flam: state.controlBinding(\.flamButtonActive),
            darkOverride: isLinn,
            subtitleOverride: isLinn ? "LINN EPROM" : "RHYTHM COMPOSER",
            controlTitle: { id, fallback in
                guard isLinn else { return fallback }
                switch id {
                case .d9BdAttack, .d9SdTone: return "FILT"
                case .d9SdSnappy: return "DEC"
                case .d9ChDecay: return "HH.D"
                default: return fallback
                }
            },
            headerAccessory: {
                HStack(spacing: 4) {
                    RackPopupMenu(state.engineKind.shortTitle, width: 78, items: Drum909EngineKind.allCases.map { kind in
                        RackPopupItem(kind.title, id: "d9_eng_\(kind.rawValue)") { state.setLinnEngine(kind) }
                    }).accessibilityLabel("Drum 2 Engine")
                    if isLinn {
                        RackPopupMenu(state.activeLinnKitTitle, width: 112, items: linnKitMenuItems)
                            .accessibilityLabel("Linn PROM-Kit")
                        Button("PROM") { showsLinnEditor = true }
                            .buttonStyle(RackButtonStyle(selected: !state.linnChipIDs.allSatisfy({ $0 == nil }), tint: RackDesign.amber, compact: true, height: 18))
                            .accessibilityLabel("Linn Sound- und PROM-Editor öffnen")
                            .help("LinnDrum PROM-Chips (378 Chips), Tuning & Stereo-Pan bearbeiten")
                    } else {
                        RackPopupMenu(engine.builtinModID(unit: 3).flatMap(BuiltinModCatalog.preset)?.name ?? "Werkssamples", width: 120,
                            items: [RackPopupItem("Werkssamples") { engine.openBuiltinMod(nil, unit: 3) }] + BuiltinModCatalog.presets.map { preset in
                                RackPopupItem(preset.name, id: preset.id) { engine.openBuiltinMod(preset, unit: 3) }
                            }).accessibilityLabel("Drum 2 Klangset")
                    }
                }
            }) {
                RackPatternRail(title: "PATTERN", bank: state.controlBinding(\.selectedBank), pattern: state.controlBinding(\.selectedPatternInBank), length: Binding(get: { state.currentPattern.stepCount }, set: { state.currentPattern.stepCount = $0 }), editorTitle: "Raster", editorActive: editorTarget == 3,
                    toggleEditor: { editorTarget = editorTarget == 3 ? nil : 3 }, randomize: { PatternOperations.randomizeTR909(pattern: &state.currentPattern) }, clear: { state.clearCurrentPattern() },
                    copy: { PatternClipboard.shared.copy(state.currentPattern) }, paste: { if let pattern = PatternClipboard.shared.copiedTR909 { state.currentPattern = pattern } },
                    load: { engine.openPattern(unit: 3) }, save: { engine.savePattern(unit: 3) }, compact: true)
        }
        .sheet(isPresented: $showsLinnEditor) {
            LinnDrumVoiceEditor(state: state) { inst in
                engine.controller.liveNoteOn(unit: 3, note: inst, velocity: 0.85)
            }
        }
    }

    private var linnKitMenuItems: [RackPopupItem] {
        var items: [RackPopupItem] = [
            RackPopupItem("Werk-EPROMs (\(state.engineKind.shortTitle))", id: "linn_factory") { state.applyLinnKit(nil) },
            RackPopupItem("Percussion (Congas · CB · Cab · Tamb)", id: "linn_perc") { state.applyLinnPercussionSet() },
            RackPopupItem("── KLASSIKER-KITS ──") {}
        ]
        for kit in LinnDrumCatalog.classicKits {
            items.append(RackPopupItem(kit.name, id: "linn_kit_\(kit.id)") { state.applyLinnKit(kit.index) })
        }
        items.append(RackPopupItem("── GENRE-KITS ──") {})
        for kit in LinnDrumCatalog.genreKits {
            items.append(RackPopupItem(kit.name, id: "linn_kit_\(kit.id)") { state.applyLinnKit(kit.index) })
        }
        return items
    }
}

@MainActor private struct RackDrumMachine<State: RackMixState, HeaderAccessory: View, Rail: View>: View {
    let state: State
    let engine: AudioEngine
    let title: String
    let unit: Int
    let channels: [RackDrumChannel<State>]
    let playback: PlaybackIndicator
    @Binding var selected: Int
    let stepValues: [UInt8]
    let length: Int
    let stepAction: (Int) -> Void
    let setStepAction: (Int, UInt8) -> Void
    let channelTitle: (Int) -> String
    let variant: (Int) -> Binding<Bool>?
    let audition: (Int) -> Void
    var flam: Binding<Bool>?
    var darkOverride: Bool? = nil
    var subtitleOverride: String? = nil
    var controlTitle: ((ParameterID, String) -> String)? = nil
    @ViewBuilder let headerAccessory: () -> HeaderAccessory
    @ViewBuilder let rail: () -> Rail
    private var dark: Bool { darkOverride ?? (unit == 2) }
    private var isLinnTheme: Bool { unit == 3 && dark }
    @State private var stepPage = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(title).font(.system(size: isLinnTheme ? 15 : 18, weight: .heavy, design: .rounded))
                    .foregroundStyle(isLinnTheme ? RackDesign.amber : dark ? RackDesign.orange : Color(white: 0.2))
                    .lineLimit(1)
                headerAccessory()
                Spacer(minLength: 2)
                Text(subtitleOverride ?? "RHYTHM COMPOSER").font(.system(size: 8, weight: .bold, design: .monospaced)).foregroundStyle(dark ? Color(white: 0.6) : Color(white: 0.35)).lineLimit(1)
            }.padding(.horizontal, unit == 3 ? 10 : 16).frame(height: 26)
            HStack(alignment: .top, spacing: 0) {
                rail().frame(height: RackDesignLayout.drumBodyHeight)
                VStack(spacing: 2) {
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(channels) { channel in
                            VStack(spacing: 2) {
                                Button(channelTitle(channel.id)) { selected = channel.id; audition(channel.id) }
                                    .font(.system(size: 9, weight: .heavy, design: .monospaced))
                                    .foregroundStyle(selected == channel.id ? (isLinnTheme ? RackDesign.amber : RackDesign.orange) : dark ? Color(white: 0.85) : Color(white: 0.15))
                                    .buttonStyle(.plain).frame(height: 16)
                                    .accessibilityLabel("\(title) \(channelTitle(channel.id)) auswählen und vorhören")
                                ForEach(channel.controls) { control in
                                    RackDescriptorKnob(state: state, control: control, dark: dark, titleOverride: controlTitle?(control.id, control.title))
                                }
                                if let binding = variant(channel.id) {
                                    Button { binding.wrappedValue.toggle() } label: {
                                        Text(binding.wrappedValue ? "ALT" : "STD").font(.system(size: 7, weight: .bold))
                                            .padding(2).background(binding.wrappedValue ? RackDesign.orange : Color.gray.opacity(0.3)).foregroundStyle(Color.black)
                                    }.buttonStyle(.plain).accessibilityLabel("\(title) \(channel.title) Variante")
                                }
                            }.frame(maxWidth: .infinity).frame(height: 126, alignment: .top)
                                .background(selected == channel.id ? (isLinnTheme ? RackDesign.amber : RackDesign.orange).opacity(0.09) : Color.clear)
                        }
                    }
                    if let flam {
                        HStack {
                            Button("FLAM") { flam.wrappedValue.toggle() }.buttonStyle(RackButtonStyle(selected: flam.wrappedValue, compact: true, height: 16))
                            Text("⌘ Hit · ⌥ Accent · ⌘⌥ Flam").font(.system(size: 8)).foregroundStyle(dark ? Color(white: 0.65) : Color(white: 0.3))
                            Spacer()
                        }.frame(height: 16)
                    } else {
                        HStack { Text("\(channelTitle(selected)) · STEP SEQUENCER").font(.system(size: 8, weight: .bold, design: .monospaced)).foregroundStyle(Color(white: 0.7)); Spacer() }.frame(height: 16)
                    }
                    CompactStepPagePicker(page: $stepPage)
                    stepKeys
                }.padding(.horizontal, 6)
                RackMixerStrip(state: state, solo: engine.soloState, unit: unit, compact: true, fxState: engine.fxState).frame(height: RackDesignLayout.drumBodyHeight)
            }
        }
        .background {
            if isLinnTheme { LinearGradient(colors: [Color(red: 0.22, green: 0.19, blue: 0.17), Color(red: 0.11, green: 0.095, blue: 0.085)], startPoint: .top, endPoint: .bottom) }
            else if dark { LinearGradient(colors: [Color(red: 0.24, green: 0.21, blue: 0.18), Color(white: 0.1)], startPoint: .top, endPoint: .bottom) }
            else { LinearGradient(colors: [Color(red: 0.84, green: 0.83, blue: 0.77), Color(red: 0.73, green: 0.72, blue: 0.66)], startPoint: .top, endPoint: .bottom) }
        }.frame(height: RackDesignLayout.drumHeight).overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.black))
    }
    private var stepKeys: some View {
        HStack(spacing: 3) {
            ForEach(0..<16, id: \.self) { local in
                let index = stepPage * 16 + local
                VStack(spacing: 2) {
                    PlaybackLED(playback: playback, step: index, color: .yellow, diameter: 3)
                    Button { stepAction(index) } label: {
                        Text(stepValues[index] >= 3 ? "F" : "\(index + 1)").font(.system(size: 7, weight: .medium))
                            .foregroundStyle(Color.black.opacity(0.8)).frame(maxWidth: .infinity).frame(height: 22)
                            .background(RoundedRectangle(cornerRadius: 2).fill(stepColor(index)))
                            .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(stepValues[index] > 0 ? RackDesign.orange : Color.black, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(index >= length)
                    .accessibilityLabel("\(title) \(channelTitle(selected)) Step \(index + 1)")
                    .accessibilityValue(stepValues[index] == 0 ? "aus" : stepValues[index] == 4 ? "Flam mit Accent" : stepValues[index] == 3 ? "Flam" : stepValues[index] == 2 ? "Accent" : "an")
                }
            }
        }
        .padding(.bottom, 3)
        .overlay(
            StepRowDragSurface(
                stepPage: stepPage,
                stepCount: length,
                stepValues: stepValues,
                is909: unit == 3,
                flamActive: flam?.wrappedValue ?? false,
                onSingleClick: { step in
                    stepAction(step)
                },
                onSetStep: { step, val in
                    setStepAction(step, val)
                }
            )
        )
    }
    private func stepColor(_ index: Int) -> Color {
        guard index < length else { return Color(white: 0.3) }
        if unit == 3 {
            switch stepValues[index] {
            case 1: return RackDesign.orange
            case 2: return Color(red: 1, green: 0.85, blue: 0.2)
            case 3, 4: return Color(red: 0.75, green: 0.55, blue: 0.95)
            default: return isLinnTheme ? Color(red: 0.40, green: 0.37, blue: 0.33) : Color(red: 0.72, green: 0.71, blue: 0.65)
            }
        }
        return [Color(red: 0.85, green: 0.19, blue: 0.12), RackDesign.orange, Color(red: 0.95, green: 0.77, blue: 0.15), Color(white: 0.8)][index % 16 / 4]
    }
}

/// Drag gesture surface allowing users to click and drag across step buttons to activate or deactivate multiple steps at once.
@MainActor private struct StepRowDragSurface: NSViewRepresentable {
    let stepPage: Int
    let stepCount: Int
    let stepValues: [UInt8]
    let is909: Bool
    let flamActive: Bool
    let onSingleClick: (Int) -> Void
    let onSetStep: (Int, UInt8) -> Void
    
    func makeNSView(context: Context) -> StepRowDragView {
        StepRowDragView()
    }
    
    func updateNSView(_ view: StepRowDragView, context: Context) {
        view.stepPage = stepPage
        view.stepCount = stepCount
        view.stepValues = stepValues
        view.is909 = is909
        view.flamActive = flamActive
        view.onSingleClick = onSingleClick
        view.onSetStep = onSetStep
    }
}

@MainActor private final class StepRowDragView: NSView {
    var stepPage: Int = 0
    var stepCount: Int = 16
    var stepValues: [UInt8] = []
    var is909: Bool = false
    var flamActive: Bool = false
    var onSingleClick: ((Int) -> Void)?
    var onSetStep: ((Int, UInt8) -> Void)?
    
    private var initialStepIndex: Int?
    private var initialStepNeedsDeactivationOnDrag = false
    private var dragTargetValue: UInt8 = 0
    private var lastAppliedStep: Int?
    private var didDrag = false
    
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(false)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }
    
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
    
    private func stepIndex(at location: NSPoint) -> Int? {
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let yMin: CGFloat = didDrag ? -40 : 0
        let yMax: CGFloat = didDrag ? (bounds.height + 40) : bounds.height
        guard location.y >= yMin && location.y <= yMax else { return nil }
        
        let x = max(0, min(bounds.width - 0.1, location.x))
        let pitch = (bounds.width + 3.0) / 16.0
        guard pitch > 0 else { return nil }
        let local = max(0, min(15, Int(x / pitch)))
        let globalIndex = stepPage * 16 + local
        guard globalIndex < stepCount else { return nil }
        return globalIndex
    }
    
    override func mouseDown(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        guard let step = stepIndex(at: loc) else { return }
        
        initialStepIndex = step
        lastAppliedStep = step
        didDrag = false
        
        let currentVal = step < stepValues.count ? stepValues[step] : 0
        let command = event.modifierFlags.contains(.command)
        let option = event.modifierFlags.contains(.option)
        
        if currentVal > 0 {
            // Starting on an active step -> intent to DEACTIVATE (0)
            dragTargetValue = 0
            if is909 && currentVal == 1 && !command && !option && !flamActive {
                // In 909 normal cycle mode, step 1 single click cycles to 2,
                // but dragging will deactivate it to 0!
                initialStepNeedsDeactivationOnDrag = true
            } else {
                initialStepNeedsDeactivationOnDrag = false
                onSetStep?(step, 0)
            }
        } else {
            // Starting on an inactive step -> intent to ACTIVATE
            initialStepNeedsDeactivationOnDrag = false
            let target: UInt8 = flamActive ? 3 : (command && option ? 3 : (option ? 2 : 1))
            dragTargetValue = target
            onSetStep?(step, target)
        }
    }
    
    override func mouseDragged(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        guard let step = stepIndex(at: loc) else { return }
        
        if step != initialStepIndex {
            didDrag = true
            if initialStepNeedsDeactivationOnDrag, let initStep = initialStepIndex {
                initialStepNeedsDeactivationOnDrag = false
                onSetStep?(initStep, 0)
            }
        }
        
        if lastAppliedStep != step {
            lastAppliedStep = step
            onSetStep?(step, dragTargetValue)
        }
    }
    
    override func mouseUp(with event: NSEvent) {
        defer {
            initialStepIndex = nil
            lastAppliedStep = nil
            initialStepNeedsDeactivationOnDrag = false
            didDrag = false
        }
        
        guard let initial = initialStepIndex else { return }
        
        if !didDrag && initialStepNeedsDeactivationOnDrag {
            // Single-click on 909 step 1 without dragging -> cycle to 2
            onSingleClick?(initial)
        }
    }
}

@MainActor struct RackCollapsedDrumRail: View {
    @Binding var activeUnit: Int?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "circle.grid.2x2.fill")
                .font(.system(size: 11))
                .foregroundStyle(RackDesign.orange)
            Text("DRUM PATTERN-RASTER")
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .foregroundStyle(Color(white: 0.75))
            Text("·  TR-808 & TR-909 Step-Grid")
                .font(.system(size: 9.5))
                .foregroundStyle(Color(white: 0.45))
            Spacer(minLength: 0)
            Button {
                activeUnit = 2
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                    Text("Drum 1 (TR-808) Raster")
                }
            }
            .buttonStyle(RackButtonStyle(selected: false, compact: true, height: 20))
            .accessibilityLabel("Drum 1 TR-808 Raster öffnen")

            Button {
                activeUnit = 3
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                    Text("Drum 2 (TR-909) Raster")
                }
            }
            .buttonStyle(RackButtonStyle(selected: false, compact: true, height: 20))
            .accessibilityLabel("Drum 2 TR-909 Raster öffnen")
        }
        .padding(.horizontal, 10)
        .frame(height: 24)
        .background(RackDesign.graphite)
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.black, lineWidth: 1))
    }
}


