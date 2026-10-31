import SwiftUI
import Combine
import RedbirdCore

@MainActor struct RackEffectsPanel: View {
    let state: MasterFXState
    let meter: VUMeterState
    let backend: SoundEngineBackend
    let bpm: Double
    let sampleRate: Double
    @State private var editingCustom = false
    @StateObject private var presentation: RackPresentationObserver
    init(state: MasterFXState, meter: VUMeterState, backend: SoundEngineBackend = .cxxDirect, bpm: Double = 120, sampleRate: Double = 48000) {
        self.state = state; self.meter = meter; self.backend = backend; self.bpm = bpm; self.sampleRate = sampleRate
        _presentation = StateObject(wrappedValue: RackPresentationObserver.effects(state))
    }
    var body: some View {
        let _ = presentation
        VStack(spacing: 4) {
            master.frame(height: 182)
            pcf.frame(height: 248)
            delay.frame(height: 148)
            effectKnobs("DISTORTION", power: state.controlBinding(\.distOn), first: "AMOUNT", firstPath: \.distAmount, firstPublisher: \.$distAmount, firstID: .fxDistAmount, second: "SHAPE", secondPath: \.distShape, secondPublisher: \.$distShape, secondID: .fxDistShape, firstDefault: 0.3)
            effectKnobs("COMPRESSOR", power: state.controlBinding(\.compOn), first: "RATIO", firstPath: \.compRatio, firstPublisher: \.$compRatio, firstID: .fxCompRatio, second: "THRESH", secondPath: \.compThres, secondPublisher: \.$compThres, secondID: .fxCompThres)
        }.foregroundStyle(Color(white: 0.84)).frame(width: 190)
        .sheet(isPresented:$editingCustom) { CustomPCFEditor(state:state,bpm:bpm,sampleRate:sampleRate) }
    }
    private var master: some View {
        VStack(spacing: 5) {
            HStack {
                Text("MASTER").font(.system(size: 13, weight: .bold))
                Spacer()
                Button("COMP") { state.masterCompOn.toggle() }.buttonStyle(RackButtonStyle(selected: state.masterCompOn, compact: true, height: 20))
            }.padding(.horizontal, 12)
            HStack(alignment: .top, spacing: 24) {
                VStack(spacing: 3) {
                    ZStack {
                        NativeLiveMeter(meter: meter, kind: .rackMaster).frame(width: 82, height: 112)
                        VStack {
                            ForEach([0, -6, -12, -18, -24, -30, -36], id: \.self) { level in
                                Text("\(level)").font(.system(size: 8.5, design: .monospaced))
                                if level != -36 { Spacer(minLength: 0) }
                            }
                        }.frame(width: 28, height: 112)
                    }
                    HStack { Text("L"); Spacer(); Text("R") }.font(.system(size: 9)).frame(width: 74)
                }
                VStack(spacing: 6) {
                    Text("VOL").font(.system(size: 9, weight: .bold, design: .monospaced))
                    RackFader(value: state.controlBinding(\.masterVolume), publisher: state.$masterVolume.eraseToAnyPublisher(), height: 92, showMixerGain:true).midiLearnParameter(.fxMasterVolume)
                }
            }
        }.padding(.vertical, 6).frame(maxWidth: .infinity).modifier(RackPanelSurface())
    }
    private var pcf: some View {
        VStack(spacing: 6) {
            HStack(spacing:4) {
                power("PCF", binding: state.controlBinding(\.pcfOn))
                Picker("PCF-Einheit",selection:Binding(get:{state.pcfConfiguration.mode},set:{state.pcfConfiguration.mode=$0})) {
                    Text("Classic").tag(PCFConfiguration.Mode.classic)
                    Text("Custom").tag(PCFConfiguration.Mode.custom).disabled(backend != .cxxDirect)
                }.labelsHidden().frame(width:82).font(.system(size:10))
            }
            if state.pcfConfiguration.mode == .custom {
                Button("Pattern bearbeiten …") { editingCustom = true }.buttonStyle(RackButtonStyle(compact: true, height: 21))
                CustomPCFGraph(state:state,bpm:bpm,sampleRate:sampleRate).frame(height:34)
                HStack(spacing:5) {
                    Button("LP") { state.pcfConfiguration.bandpass=false }.buttonStyle(RackButtonStyle(selected:!state.pcfConfiguration.bandpass, compact: true, height: 20))
                    Button("BP") { state.pcfConfiguration.bandpass=true }.buttonStyle(RackButtonStyle(selected:state.pcfConfiguration.bandpass, compact: true, height: 20))
                }
                HStack(spacing:14) {
                    customFader("FREQ",path:\.frequency,id:.customPcfFrequency)
                    customFader("Q",path:\.resonance,id:.customPcfResonance)
                    customFader("AMT",path:\.amount,id:.customPcfAmount)
                    customFader("GLIDE",path:\.smoothing,id:.customPcfSmoothing)
                }
            } else {
            HStack(spacing: 9) {
                Button { state.pcfPattern = max(0, state.pcfPattern - 1) } label: { Image(systemName: "chevron.left") }.buttonStyle(RackButtonStyle(compact: true, height: 22)).accessibilityLabel("Vorheriges PCF-Pattern")
                Text(String(format: "%02d", state.pcfPattern + 1)).font(.system(size: 20, weight: .medium, design: .monospaced)).foregroundStyle(RackDesign.cyan).frame(width: 44).background(Color.black)
                Button { state.pcfPattern = min(54, state.pcfPattern + 1) } label: { Image(systemName: "chevron.right") }.buttonStyle(RackButtonStyle(compact: true, height: 22)).accessibilityLabel("Nächstes PCF-Pattern")
            }
            PCFPreviewView(state: state, backend: backend, bpm: bpm, sampleRate: sampleRate)
            HStack(spacing: 5) {
                Button("LP") { state.pcfIsBP = false }.buttonStyle(RackButtonStyle(selected: !state.pcfIsBP, compact: true, height: 20))
                Button("BP") { state.pcfIsBP = true }.buttonStyle(RackButtonStyle(selected: state.pcfIsBP, compact: true, height: 20))
            }
            HStack(spacing: 14) {
                fader("FREQ", \.pcfFreq, \.$pcfFreq, .fxPcfFreq)
                fader("Q", \.pcfQ, \.$pcfQ, .fxPcfQ)
                fader("AMT", \.pcfAmt, \.$pcfAmt, .fxPcfAmt)
                fader("DEC", \.pcfDec, \.$pcfDec, .fxPcfDec)
            }
            }
        }.padding(10).frame(maxWidth: .infinity).modifier(RackPanelSurface())
    }
    private func customFader(_ title:String,path:WritableKeyPath<PCFConfiguration,Float>,id:ParameterID)->some View {
        VStack(spacing:4) {
            RackFader(value:Binding(get:{state.pcfConfiguration[keyPath:path]},set:{state.pcfConfiguration[keyPath:path]=$0}),publisher:state.$pcfConfiguration.map { $0[keyPath:path] }.eraseToAnyPublisher(),height:58).midiLearnParameter(id)
            Text(title).font(.system(size:8,weight:.bold,design:.monospaced))
        }
    }
    private var delay: some View {
        VStack(spacing: 5) {
            power("DELAY", binding: state.controlBinding(\.delayOn))
            HStack(spacing: 6) {
                Button { state.delaySteps = max(1, state.delaySteps - 1) } label: { Image(systemName: "chevron.left") }.buttonStyle(RackButtonStyle(compact: true, height: 21)).accessibilityLabel("Delay-Schritte verringern")
                Text(String(format: "%02d", state.delaySteps)).font(.system(size: 20, design: .monospaced)).foregroundStyle(RackDesign.cyan).frame(width: 44, height: 24).background(Color.black)
                Text("STEPS").font(.system(size: 9))
                Button { state.delaySteps = min(16, state.delaySteps + 1) } label: { Image(systemName: "chevron.right") }.buttonStyle(RackButtonStyle(compact: true, height: 21)).accessibilityLabel("Delay-Schritte erhöhen")
            }
            HStack(spacing: 4) {
                Button("16TH") { state.delayIsTriplet = false }.buttonStyle(RackButtonStyle(selected: !state.delayIsTriplet, compact: true, height: 20))
                Button("3-LET") { state.delayIsTriplet = true }.buttonStyle(RackButtonStyle(selected: state.delayIsTriplet, compact: true, height: 20))
            }
            HStack(spacing: 24) {
                knob("PAN", \.delayPan, \.$delayPan, .fxDelayPan)
                knob("F.BACK", \.delayFeedback, \.$delayFeedback, .fxDelayFeedback, defaultValue: 0.45)
            }
        }.padding(10).frame(maxWidth: .infinity).modifier(RackPanelSurface())
    }
    private func effectKnobs(_ title: String, power binding: Binding<Bool>, first: String, firstPath: ReferenceWritableKeyPath<MasterFXState, Float>, firstPublisher: KeyPath<MasterFXState, Published<Float>.Publisher>, firstID: ParameterID, second: String, secondPath: ReferenceWritableKeyPath<MasterFXState, Float>, secondPublisher: KeyPath<MasterFXState, Published<Float>.Publisher>, secondID: ParameterID, firstDefault: Float = 0.5) -> some View {
        VStack(spacing: 8) {
            power(title, binding: binding)
            HStack(spacing: 24) {
                knob(first, firstPath, firstPublisher, firstID, defaultValue: firstDefault)
                knob(second, secondPath, secondPublisher, secondID)
            }
        }.padding(10).frame(maxWidth: .infinity).frame(height: title == "COMPRESSOR" ? 116 : 112).modifier(RackPanelSurface())
    }
    private func power(_ title: String, binding: Binding<Bool>) -> some View {
        Button { binding.wrappedValue.toggle() } label: {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2).fill(binding.wrappedValue ? Color.green : Color(white: 0.2)).frame(width: 10, height: 10)
                    .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color.black, lineWidth: 2))
                Text(title).font(.system(size: 12.5, weight: .medium))
                Spacer(minLength: 0)
                NativeLiveMeter(meter: meter, kind: .mini, enabled: binding.wrappedValue).frame(width: 12, height: 6)
            }
        }.buttonStyle(.plain).accessibilityLabel("\(title) einschalten").accessibilityValue(binding.wrappedValue ? "an" : "aus")
    }
    private func knob(_ title: String, _ path: ReferenceWritableKeyPath<MasterFXState, Float>, _ publisher: KeyPath<MasterFXState, Published<Float>.Publisher>, _ id: ParameterID, defaultValue: Float = 0.5) -> some View {
        RackKnob(title, value: state.controlBinding(path), publisher: state[keyPath: publisher].eraseToAnyPublisher(), diameter: 36, tint: RackDesign.cyan, dark: true, defaultValue: defaultValue).midiLearnParameter(id)
    }
    private func fader(_ title: String, _ path: ReferenceWritableKeyPath<MasterFXState, Float>, _ publisher: KeyPath<MasterFXState, Published<Float>.Publisher>, _ id: ParameterID) -> some View {
        VStack(spacing: 5) {
            RackFader(value: state.controlBinding(path), publisher: state[keyPath: publisher].eraseToAnyPublisher(), height: 62, defaultValue: 0.5).midiLearnParameter(id).accessibilityLabel("PCF \(title)")
            Text(title).font(.system(size: 8, weight: .bold, design: .monospaced))
        }
    }
}
