import SwiftUI
import Combine
import RedbirdCore

/// Observes only discrete FX routing booleans & non-zero delay send state across all 4 units
/// so continuous knob sweeps never trigger effects-bar re-renders.
@MainActor private final class RackEffectsRoutingObserver: ObservableObject {
    @Published var dist: [Bool]
    @Published var pcf: [Bool]
    @Published var comp: [Bool]
    @Published var delaySent: [Bool]
    private var cancellables = Set<AnyCancellable>()

    init(engine: AudioEngine) {
        let s1 = engine.synth1State, s2 = engine.synth2State, d8 = engine.tr808State, d9 = engine.tr909State
        dist = [s1.distOn, s2.distOn, d8.distOn, d9.distOn]
        pcf = [s1.pcfOn, s2.pcfOn, d8.pcfOn, d9.pcfOn]
        comp = [s1.compOn, s2.compOn, d8.compOn, d9.compOn]
        delaySent = [s1.delaySend > 0.001, s2.delaySend > 0.001, d8.delaySend > 0.001, d9.delaySend > 0.001]

        bind(s1.$distOn, to: \.dist, index: 0)
        bind(s2.$distOn, to: \.dist, index: 1)
        bind(d8.$distOn, to: \.dist, index: 2)
        bind(d9.$distOn, to: \.dist, index: 3)

        bind(s1.$pcfOn, to: \.pcf, index: 0)
        bind(s2.$pcfOn, to: \.pcf, index: 1)
        bind(d8.$pcfOn, to: \.pcf, index: 2)
        bind(d9.$pcfOn, to: \.pcf, index: 3)

        bind(s1.$compOn, to: \.comp, index: 0)
        bind(s2.$compOn, to: \.comp, index: 1)
        bind(d8.$compOn, to: \.comp, index: 2)
        bind(d9.$compOn, to: \.comp, index: 3)

        bind(s1.$delaySend.map { $0 > 0.001 }, to: \.delaySent, index: 0)
        bind(s2.$delaySend.map { $0 > 0.001 }, to: \.delaySent, index: 1)
        bind(d8.$delaySend.map { $0 > 0.001 }, to: \.delaySent, index: 2)
        bind(d9.$delaySend.map { $0 > 0.001 }, to: \.delaySent, index: 3)
    }

    private func bind<P: Publisher>(_ pub: P, to keyPath: ReferenceWritableKeyPath<RackEffectsRoutingObserver, [Bool]>, index: Int)
    where P.Output == Bool, P.Failure == Never {
        pub.removeDuplicates().sink { [weak self] value in
            guard let self, self[keyPath: keyPath][index] != value else { return }
            self[keyPath: keyPath][index] = value
        }.store(in: &cancellables)
    }
}

/// Horizontal 19-inch Master Effects unit mounted directly below the mixer.
@MainActor struct RackHorizontalEffectsBar: View {
    static let collapsedHeight: CGFloat = 30
    static let expandedHeight: CGFloat = 175

    let engine: AudioEngine
    @ObservedObject private var clock: SequencerClock
    @StateObject private var presentation: RackPresentationObserver
    @StateObject private var routing: RackEffectsRoutingObserver
    @AppStorage("rackEffectsExpanded") private var expanded = true
    @State private var editingCustom = false

    private var state: MasterFXState { engine.fxState }
    private var meter: VUMeterState { engine.vuMeter }
    private var backend: SoundEngineBackend { engine.soundEngineBackend }
    private var bpm: Double { clock.bpm }
    private var sampleRate: Double { engine.outputSampleRate }

    init(engine: AudioEngine) {
        self.engine = engine
        self.clock = engine.clock
        _presentation = StateObject(wrappedValue: RackPresentationObserver.effects(engine.fxState))
        _routing = StateObject(wrappedValue: RackEffectsRoutingObserver(engine: engine))
    }

    var body: some View {
        let _ = presentation
        VStack(spacing: 0) {
            headerBar
            if expanded {
                HStack(alignment: .top, spacing: 10) {
                    distortionSection.frame(width: 250)
                    pcfSection.frame(width: 508)
                    delaySection.frame(width: 340)
                    compressorSection.frame(width: 300)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 10)
            }
        }
        .foregroundStyle(Color(white: 0.86))
        .frame(width: RackDesignLayout.width)
        .transaction { $0.animation = nil }
        .modifier(RackPanelSurface())
        .sheet(isPresented: $editingCustom) {
            CustomPCFEditor(state: state, bpm: bpm, sampleRate: sampleRate)
        }
    }

    private var headerBar: some View {
        HStack(spacing: 14) {
            Button { expanded.toggle() } label: {
                HStack(spacing: 6) {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                    Text("Master-Effekte")
                }
                .font(.system(size: 13, weight: .bold, design: .monospaced))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Master-Effekte")
            .accessibilityValue(expanded ? "aufgeklappt" : "eingeklappt")

            HStack(spacing: 8) {
                quickPowerPill("DIST", isOn: state.distOn) { state.distOn.toggle() }
                quickPowerPill("PCF", isOn: state.pcfOn) { state.pcfOn.toggle() }
                quickPowerPill("DELAY", isOn: state.delayOn) { state.delayOn.toggle() }
                quickPowerPill("COMP", isOn: state.compOn) { state.compOn.toggle() }
            }

            Spacer(minLength: 8)
            Text("Distortion · Pattern Controlled Filter · Delay · Compressor")
                .font(.system(size: 10))
                .foregroundStyle(Color.gray)
                .lineLimit(1)
        }
        .padding(.horizontal, 24)
        .frame(height: Self.collapsedHeight)
    }

    private func quickPowerPill(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Circle().fill(isOn ? Color.green : Color.gray.opacity(0.4)).frame(width: 6, height: 6)
                Text(title).font(.system(size: 9.5, weight: .semibold, design: .monospaced))
            }
        }
        .buttonStyle(RackButtonStyle(selected: isOn, compact: true, height: 20))
        .accessibilityLabel("\(title) Effekt ein/aus")
    }

    // MARK: - Distortion Section
    private var distortionSection: some View {
        VStack(spacing: 6) {
            powerHeader("DISTORTION", binding: state.controlBinding(\.distOn), signalActive: routing.dist.contains(true))
            HStack(spacing: 20) {
                knob("AMOUNT", \.distAmount, \.$distAmount, .fxDistAmount, defaultValue: 0.3)
                knob("SHAPE", \.distShape, \.$distShape, .fxDistShape, defaultValue: 0.5)
            }
            Spacer(minLength: 0)
            channelRoutingStrip(flags: routing.dist, globalOn: state.distOn) { toggleDist($0) }
        }
        .padding(10)
        .frame(height: 135)
        .background(RackDesign.graphite)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.white.opacity(0.1)))
    }

    // MARK: - PCF Section
    private var pcfSection: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                powerHeader("PCF", binding: state.controlBinding(\.pcfOn), signalActive: routing.pcf.contains(true))
                channelRoutingStrip(flags: routing.pcf, globalOn: state.pcfOn) { togglePCF($0) }
                Spacer(minLength: 4)
                Picker("PCF-Einheit", selection: Binding(get: { state.pcfConfiguration.mode }, set: { state.pcfConfiguration.mode = $0 })) {
                    Text("Classic").tag(PCFConfiguration.Mode.classic)
                    Text("Custom").tag(PCFConfiguration.Mode.custom).disabled(backend != .cxxDirect)
                }
                .labelsHidden()
                .frame(width: 82)
                .font(.system(size: 10))
            }

            HStack(alignment: .top, spacing: 14) {
                // Left sub-column: Pattern Selection & Graph
                VStack(spacing: 6) {
                    if state.pcfConfiguration.mode == .custom {
                        HStack(spacing: 6) {
                            Button("Bearbeiten …") { editingCustom = true }
                                .buttonStyle(RackButtonStyle(compact: true, height: 21))
                            Spacer()
                            HStack(spacing: 3) {
                                Button("LP") { state.pcfConfiguration.bandpass = false }
                                    .buttonStyle(RackButtonStyle(selected: !state.pcfConfiguration.bandpass, compact: true, height: 20))
                                Button("BP") { state.pcfConfiguration.bandpass = true }
                                    .buttonStyle(RackButtonStyle(selected: state.pcfConfiguration.bandpass, compact: true, height: 20))
                            }
                        }
                        CustomPCFGraph(state: state, bpm: bpm, sampleRate: sampleRate)
                            .frame(width: 200, height: 48)
                            .clipShape(RoundedRectangle(cornerRadius: 2))
                    } else {
                        HStack(spacing: 6) {
                            Button { state.pcfPattern = max(0, state.pcfPattern - 1) } label: { Image(systemName: "chevron.left") }
                                .buttonStyle(RackButtonStyle(compact: true, height: 20))
                                .accessibilityLabel("Vorheriges PCF-Pattern")
                            Text(String(format: "%02d", state.pcfPattern + 1))
                                .font(.system(size: 16, weight: .medium, design: .monospaced))
                                .foregroundStyle(RackDesign.cyan)
                                .frame(width: 36, height: 20)
                                .background(Color.black)
                            Button { state.pcfPattern = min(54, state.pcfPattern + 1) } label: { Image(systemName: "chevron.right") }
                                .buttonStyle(RackButtonStyle(compact: true, height: 20))
                                .accessibilityLabel("Nächstes PCF-Pattern")
                            Spacer()
                            HStack(spacing: 3) {
                                Button("LP") { state.pcfIsBP = false }
                                    .buttonStyle(RackButtonStyle(selected: !state.pcfIsBP, compact: true, height: 20))
                                Button("BP") { state.pcfIsBP = true }
                                    .buttonStyle(RackButtonStyle(selected: state.pcfIsBP, compact: true, height: 20))
                            }
                        }
                        PCFPreviewView(state: state, backend: backend, bpm: bpm, sampleRate: sampleRate)
                            .frame(width: 200, height: 48)
                            .clipShape(RoundedRectangle(cornerRadius: 2))
                    }
                }
                .frame(width: 204)

                // Right sub-column: 4 Cutoff Envelope Faders
                HStack(spacing: 12) {
                    if state.pcfConfiguration.mode == .custom {
                        customFader("FREQ", path: \.frequency, id: .customPcfFrequency)
                        customFader("Q", path: \.resonance, id: .customPcfResonance)
                        customFader("AMT", path: \.amount, id: .customPcfAmount)
                        customFader("GLIDE", path: \.smoothing, id: .customPcfSmoothing)
                    } else {
                        fader("FREQ", \.pcfFreq, \.$pcfFreq, .fxPcfFreq)
                        fader("Q", \.pcfQ, \.$pcfQ, .fxPcfQ)
                        fader("AMT", \.pcfAmt, \.$pcfAmt, .fxPcfAmt)
                        fader("DEC", \.pcfDec, \.$pcfDec, .fxPcfDec)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(height: 135)
        .background(RackDesign.graphite)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.white.opacity(0.1)))
    }

    // MARK: - Delay Section
    private var delaySection: some View {
        VStack(spacing: 8) {
            powerHeader("DELAY", binding: state.controlBinding(\.delayOn), signalActive: routing.delaySent.contains(true))
            HStack(spacing: 16) {
                VStack(spacing: 5) {
                    HStack(spacing: 4) {
                        Button { state.delaySteps = max(1, state.delaySteps - 1) } label: { Image(systemName: "chevron.left") }
                            .buttonStyle(RackButtonStyle(compact: true, height: 20))
                            .accessibilityLabel("Delay-Schritte verringern")
                        Text(String(format: "%02d", state.delaySteps))
                            .font(.system(size: 16, design: .monospaced))
                            .foregroundStyle(RackDesign.cyan)
                            .frame(width: 32, height: 20)
                            .background(Color.black)
                        Button { state.delaySteps = min(16, state.delaySteps + 1) } label: { Image(systemName: "chevron.right") }
                            .buttonStyle(RackButtonStyle(compact: true, height: 20))
                            .accessibilityLabel("Delay-Schritte erhöhen")
                    }
                    Text("STEPS").font(.system(size: 8, weight: .bold, design: .monospaced))
                    HStack(spacing: 3) {
                        Button("16TH") { state.delayIsTriplet = false }
                            .buttonStyle(RackButtonStyle(selected: !state.delayIsTriplet, compact: true, height: 19))
                        Button("3-LET") { state.delayIsTriplet = true }
                            .buttonStyle(RackButtonStyle(selected: state.delayIsTriplet, compact: true, height: 19))
                    }
                }
                .frame(width: 110)

                HStack(spacing: 16) {
                    knob("PAN", \.delayPan, \.$delayPan, .fxDelayPan)
                    knob("F.BACK", \.delayFeedback, \.$delayFeedback, .fxDelayFeedback, defaultValue: 0.45)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(height: 135)
        .background(RackDesign.graphite)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.white.opacity(0.1)))
    }

    // MARK: - Compressor Section
    private var compressorSection: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                powerHeader("COMPRESSOR", binding: state.controlBinding(\.compOn), signalActive: routing.comp.contains(true) || state.masterCompOn)
                Spacer()
                Button("MASTER") { state.masterCompOn.toggle() }
                    .buttonStyle(RackButtonStyle(selected: state.masterCompOn, tint: state.compOn ? RackDesign.orange : Color(white: 0.48), compact: true, height: 19))
                    .help(state.masterCompOn && !state.compOn
                          ? "Master-Kompressor aktiviert, aber Global COMP ist AUS"
                          : "Kompressor auf Master-Summe schalten")
                    .accessibilityLabel("Master Kompressor Routing")
            }
            HStack(spacing: 24) {
                knob("RATIO", \.compRatio, \.$compRatio, .fxCompRatio)
                knob("THRESH", \.compThres, \.$compThres, .fxCompThres)
            }
            Spacer(minLength: 0)
            channelRoutingStrip(flags: routing.comp, globalOn: state.compOn) { toggleComp($0) }
        }
        .padding(10)
        .frame(height: 135)
        .background(RackDesign.graphite)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.white.opacity(0.1)))
    }

    // MARK: - Shared Controls
    private func channelRoutingStrip(flags: [Bool], globalOn: Bool, toggle: @escaping (Int) -> Void) -> some View {
        let labels = ["S1", "S2", "D1", "D2"]
        let names = ["Synth 1", "Synth 2", "Drum 1", "Drum 2"]
        return HStack(spacing: 3) {
            ForEach(0..<4, id: \.self) { i in
                Button(labels[i]) { toggle(i) }
                    .buttonStyle(RackButtonStyle(selected: flags[i], tint: globalOn ? RackDesign.orange : Color(white: 0.48), compact: true, height: 16))
                    .accessibilityLabel("\(names[i]) Effekt-Routing")
                    .accessibilityValue(flags[i] ? (globalOn ? "aktiv" : "global aus") : "aus")
                    .help(flags[i] ? (globalOn ? "\(names[i]): aktiv geroutet" : "\(names[i]): geroutet, aber Effekt ist global AUS") : "\(names[i]) auf diesen Effekt routen")
            }
        }
    }

    private func toggleDist(_ unit: Int) {
        switch unit {
        case 0: engine.synth1State.distOn.toggle()
        case 1: engine.synth2State.distOn.toggle()
        case 2: engine.tr808State.distOn.toggle()
        default: engine.tr909State.distOn.toggle()
        }
    }
    private func togglePCF(_ unit: Int) {
        switch unit {
        case 0: engine.synth1State.pcfOn.toggle()
        case 1: engine.synth2State.pcfOn.toggle()
        case 2: engine.tr808State.pcfOn.toggle()
        default: engine.tr909State.pcfOn.toggle()
        }
    }
    private func toggleComp(_ unit: Int) {
        switch unit {
        case 0: engine.synth1State.compOn.toggle()
        case 1: engine.synth2State.compOn.toggle()
        case 2: engine.tr808State.compOn.toggle()
        default: engine.tr909State.compOn.toggle()
        }
    }

    private func powerHeader(_ title: String, binding: Binding<Bool>, signalActive: Bool = true) -> some View {
        Button { binding.wrappedValue.toggle() } label: {
            HStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(binding.wrappedValue ? Color.green : Color(white: 0.2))
                    .frame(width: 9, height: 9)
                    .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color.black, lineWidth: 1.5))
                Text(title).font(.system(size: 12, weight: .bold, design: .monospaced))
                Spacer(minLength: 0)
                NativeLiveMeter(meter: meter, kind: .mini, enabled: binding.wrappedValue && signalActive)
                    .frame(width: 12, height: 6)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) einschalten")
        .accessibilityValue(binding.wrappedValue ? "an" : "aus")
    }

    private func knob(_ title: String, _ path: ReferenceWritableKeyPath<MasterFXState, Float>,
                      _ publisher: KeyPath<MasterFXState, Published<Float>.Publisher>,
                      _ id: ParameterID, defaultValue: Float = 0.5) -> some View {
        RackKnob(title, value: state.controlBinding(path),
                 publisher: state[keyPath: publisher].eraseToAnyPublisher(),
                 diameter: 36, tint: RackDesign.cyan, dark: true, defaultValue: defaultValue)
            .midiLearnParameter(id)
    }

    private func fader(_ title: String, _ path: ReferenceWritableKeyPath<MasterFXState, Float>,
                       _ publisher: KeyPath<MasterFXState, Published<Float>.Publisher>,
                       _ id: ParameterID) -> some View {
        VStack(spacing: 4) {
            RackFader(value: state.controlBinding(path),
                      publisher: state[keyPath: publisher].eraseToAnyPublisher(),
                      height: 52, defaultValue: 0.5)
                .midiLearnParameter(id)
                .accessibilityLabel("PCF \(title)")
            Text(title).font(.system(size: 8, weight: .bold, design: .monospaced))
        }
    }

    private func customFader(_ title: String, path: WritableKeyPath<PCFConfiguration, Float>, id: ParameterID) -> some View {
        VStack(spacing: 4) {
            RackFader(value: Binding(get: { state.pcfConfiguration[keyPath: path] },
                                     set: { state.pcfConfiguration[keyPath: path] = $0 }),
                      publisher: state.$pcfConfiguration.map { $0[keyPath: path] }.eraseToAnyPublisher(),
                      height: 52)
                .midiLearnParameter(id)
            Text(title).font(.system(size: 8, weight: .bold, design: .monospaced))
        }
    }
}
