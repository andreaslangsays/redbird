import SwiftUI
import Combine
import RedbirdCore

/// Horizontal 19-inch Master Effects unit mounted directly below the mixer.
@MainActor struct RackHorizontalEffectsBar: View {
    static let collapsedHeight: CGFloat = 30
    static let expandedHeight: CGFloat = 175

    let engine: AudioEngine
    @ObservedObject private var clock: SequencerClock
    @StateObject private var presentation: RackPresentationObserver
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
        VStack(spacing: 8) {
            powerHeader("DISTORTION", binding: state.controlBinding(\.distOn))
            HStack(spacing: 20) {
                knob("AMOUNT", \.distAmount, \.$distAmount, .fxDistAmount, defaultValue: 0.3)
                knob("SHAPE", \.distShape, \.$distShape, .fxDistShape, defaultValue: 0.5)
            }
            .padding(.top, 4)
            Spacer(minLength: 0)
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
                powerHeader("PCF", binding: state.controlBinding(\.pcfOn))
                Spacer()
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
            powerHeader("DELAY", binding: state.controlBinding(\.delayOn))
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
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                powerHeader("COMPRESSOR", binding: state.controlBinding(\.compOn))
                Spacer()
                Button("MASTER") { state.masterCompOn.toggle() }
                    .buttonStyle(RackButtonStyle(selected: state.masterCompOn, compact: true, height: 19))
                    .help("Kompressor auf Master-Summe schalten")
                    .accessibilityLabel("Master Kompressor Routing")
            }
            HStack(spacing: 24) {
                knob("RATIO", \.compRatio, \.$compRatio, .fxCompRatio)
                knob("THRESH", \.compThres, \.$compThres, .fxCompThres)
            }
            .padding(.top, 4)
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(height: 135)
        .background(RackDesign.graphite)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.white.opacity(0.1)))
    }

    // MARK: - Shared Controls
    private func powerHeader(_ title: String, binding: Binding<Bool>) -> some View {
        Button { binding.wrappedValue.toggle() } label: {
            HStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(binding.wrappedValue ? Color.green : Color(white: 0.2))
                    .frame(width: 9, height: 9)
                    .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color.black, lineWidth: 1.5))
                Text(title).font(.system(size: 12, weight: .bold, design: .monospaced))
                Spacer(minLength: 0)
                NativeLiveMeter(meter: meter, kind: .mini, enabled: binding.wrappedValue)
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
