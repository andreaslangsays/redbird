import RedbirdCore
import SwiftUI
import Combine

/// Authentic Drum 1 Rhythm Composer Rack Unit
public struct TR808UnitView: View {
    @Binding private var editorExpanded: Bool
    @State private var stepPage = 0
    public let state: TR808State
    @StateObject private var presentation: RackPresentationObserver
    public let clock: SequencerClock
    public let playback: PlaybackIndicator
    
    public init(state: TR808State, clock: SequencerClock, playback: PlaybackIndicator, editorExpanded: Binding<Bool> = .constant(false)) {
        _editorExpanded = editorExpanded
        self.state = state
        _presentation=StateObject(wrappedValue:RackPresentationObserver.drums808(state))
        self.clock = clock;self.playback=playback
    }
    
    public var body: some View {
        let _ = presentation
        HStack(spacing: 0) {
            // Pattern Selector Column (808 style)
            patternSelectorColumn
            
            Divider().background(Color.black)
            
            // Center Drum 1 Drum Controls & Step Matrix
            drumControlsAndMatrix
            
            Divider().background(Color.black)
            
            // Mixer Strip for 808
            mixerStrip
        }
        .frame(height: 140)
        .overlay(Rectangle().stroke(Color.black, lineWidth: 1))
    }
    
    // MARK: - Pattern Selector Column
    private var patternSelectorColumn: some View {
        VStack(spacing: 3) {
            HStack(spacing: 3) {
                RetroLED(isOn: true, color: .red, diameter: 5)
                Text("Drum 1")
                    .font(.system(size: 8, weight: .black, design: .monospaced))
                    .foregroundColor(Color(red: 0.85, green: 0.15, blue: 0.15))
            }
            .padding(.top, 4)
            
            // 1..8
            VStack(spacing: 2) {
                HStack(spacing: 2) {
                    ForEach(0..<4, id: \.self) { i in
                        StepKeyButton(
                            label: "\(i+1)",
                            isLedOn: state.selectedPatternInBank == i,
                            width: 15,
                            height: 13
                        ) {
                            state.selectedPatternInBank = i
                        }
                    }
                }
                HStack(spacing: 2) {
                    ForEach(4..<8, id: \.self) { i in
                        StepKeyButton(
                            label: "\(i+1)",
                            isLedOn: state.selectedPatternInBank == i,
                            width: 15,
                            height: 13
                        ) {
                            state.selectedPatternInBank = i
                        }
                    }
                }
            }
            
            // Bank A..D
            HStack(spacing: 2) {
                ForEach(0..<4, id: \.self) { b in
                    let label = ["A", "B", "C", "D"][b]
                    StepKeyButton(
                        label: label,
                        isLedOn: state.selectedBank == b,
                        width: 15,
                        height: 13
                    ) {
                        state.selectedBank = b
                    }
                }
            }
            
            // Steps LED with arrow buttons
            HStack(spacing: 3) {
                Text("STEPS")
                    .font(.system(size: 5.5, weight: .bold))
                    .foregroundColor(Color(white: 0.45))
                HStack(spacing: 1) {
                    Button {
                        var pat = state.currentPattern
                        pat.stepCount = max(1, pat.stepCount - 1)
                        state.currentPattern = pat
                    } label: {
                        Text("◀")
                            .font(.system(size: 6))
                            .foregroundColor(Color(white: 0.5))
                    }
                    .buttonStyle(.plain)
                    
                    LEDDisplay(text: String(format: "%02d", state.currentPattern.stepCount), digitCount: 2, fontSize: 10)
                    
                    Button {
                        var pat = state.currentPattern
                        pat.stepCount = min(64, pat.stepCount + 1)
                        state.currentPattern = pat
                    } label: {
                        Text("▶")
                            .font(.system(size: 6))
                            .foregroundColor(Color(white: 0.5))
                    }
                    .buttonStyle(.plain)
                }
            }
            
            // Pattern Edit Actions (Randomize, Clear, Copy, Paste)
            HStack(spacing: 2) {
                Button {
                    PatternOperations.randomizeTR808(pattern: &state.currentPattern)
                } label: {
                    Text("RND")
                        .font(.system(size: 5.5, weight: .bold, design: .monospaced))
                        .frame(width: 16, height: 11)
                        .background(Color(white: 0.35))
                        .foregroundColor(Color.white)
                        .cornerRadius(1.5)
                        .overlay(RoundedRectangle(cornerRadius: 1.5).stroke(Color.black.opacity(0.7), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
                .help("Randomize 808 Groove")
                
                Button {
                    PatternOperations.clearTR808(pattern: &state.currentPattern)
                } label: {
                    Text("CLR")
                        .font(.system(size: 5.5, weight: .bold, design: .monospaced))
                        .frame(width: 16, height: 11)
                        .background(Color(white: 0.35))
                        .foregroundColor(Color.white)
                        .cornerRadius(1.5)
                        .overlay(RoundedRectangle(cornerRadius: 1.5).stroke(Color.black.opacity(0.7), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
                .help("Clear Pattern")
                
                Button {
                    PatternClipboard.shared.copy(state.currentPattern)
                } label: {
                    Text("CPY")
                        .font(.system(size: 5.5, weight: .bold, design: .monospaced))
                        .frame(width: 16, height: 11)
                        .background(Color(white: 0.35))
                        .foregroundColor(Color.white)
                        .cornerRadius(1.5)
                        .overlay(RoundedRectangle(cornerRadius: 1.5).stroke(Color.black.opacity(0.7), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
                .help("Copy Pattern")
                
                Button {
                    if let copied = PatternClipboard.shared.copiedTR808 {
                        state.currentPattern = copied
                    }
                } label: {
                    Text("PST")
                        .font(.system(size: 5.5, weight: .bold, design: .monospaced))
                        .frame(width: 16, height: 11)
                        .background(Color(white: 0.35))
                        .foregroundColor(Color.white)
                        .cornerRadius(1.5)
                        .overlay(RoundedRectangle(cornerRadius: 1.5).stroke(Color.black.opacity(0.7), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
                .help("Paste Pattern")
            }
            .padding(.bottom, 2)
        }
        .frame(width: 76)
        .background(Color(red: 0.22, green: 0.20, blue: 0.19))
    }
    
    // MARK: - Drum Controls and Step Matrix
    private var drumControlsAndMatrix: some View {
        VStack(spacing: 2) {
            // Instrument Strips row
            HStack(alignment: .top, spacing: 3) {
                // AC
                instCol(inst: .accent, width: 26) {
                    paramKnob808(label: "ACC", value: state.controlBinding(\.accentLevel), publisher: state.$accentLevel.eraseToAnyPublisher(), diameter: 13, defaultValue: 0.58).midiLearnParameter(.d8AccentLevel)
                }
                
                // BD: Tone, Decay, Level
                instCol(inst: .bassDrum, width: 36) {
                    HStack(spacing: 2) {
                        paramKnob808(label: "TON", value: state.controlBinding(\.bdTone), publisher: state.$bdTone.eraseToAnyPublisher(), diameter: 10, defaultValue: 0.88).midiLearnParameter(.d8BdTone)
                        paramKnob808(label: "DEC", value: state.controlBinding(\.bdDecay), publisher: state.$bdDecay.eraseToAnyPublisher(), diameter: 10, defaultValue: 0.55).midiLearnParameter(.d8BdDecay)
                    }
                    paramKnob808(label: "LEVEL", value: state.controlBinding(\.bdLevel), publisher: state.$bdLevel.eraseToAnyPublisher(), diameter: 12, defaultValue: 0.85).midiLearnParameter(.d8BdLevel)
                }
                
                // SD: Tune, Snappy, Level
                instCol(inst: .snareDrum, width: 36) {
                    HStack(spacing: 2) {
                        paramKnob808(label: "TUN", value: state.controlBinding(\.sdTune), publisher: state.$sdTune.eraseToAnyPublisher(), diameter: 10, defaultValue: 0.74).midiLearnParameter(.d8SdTune)
                        paramKnob808(label: "SNP", value: state.controlBinding(\.sdSnappy), publisher: state.$sdSnappy.eraseToAnyPublisher(), diameter: 10, defaultValue: 0.55).midiLearnParameter(.d8SdSnappy)
                    }
                    paramKnob808(label: "LEVEL", value: state.controlBinding(\.sdLevel), publisher: state.$sdLevel.eraseToAnyPublisher(), diameter: 12, defaultValue: 0.80).midiLearnParameter(.d8SdLevel)
                }
                
                // LT / LC
                instColShared(inst: .lowTom, isAlt: state.ltIsConga, altName: "LC", width: 28, toggle: { state.ltIsConga.toggle() }) {
                    paramKnob808(label: "TUN", value: state.controlBinding(\.ltTune), publisher: state.$ltTune.eraseToAnyPublisher(), diameter: 10, defaultValue: 0.75).midiLearnParameter(.d8LtTune)
                    paramKnob808(label: "LVL", value: state.controlBinding(\.ltLevel), publisher: state.$ltLevel.eraseToAnyPublisher(), diameter: 12, defaultValue: 0.70).midiLearnParameter(.d8LtLevel)
                }
                
                // MT / MC
                instColShared(inst: .midTom, isAlt: state.mtIsConga, altName: "MC", width: 28, toggle: { state.mtIsConga.toggle() }) {
                    paramKnob808(label: "TUN", value: state.controlBinding(\.mtTune), publisher: state.$mtTune.eraseToAnyPublisher(), diameter: 10, defaultValue: 0.75).midiLearnParameter(.d8MtTune)
                    paramKnob808(label: "LVL", value: state.controlBinding(\.mtLevel), publisher: state.$mtLevel.eraseToAnyPublisher(), diameter: 12, defaultValue: 0.70).midiLearnParameter(.d8MtLevel)
                }
                
                // HT / HC
                instColShared(inst: .hiTom, isAlt: state.htIsConga, altName: "HC", width: 28, toggle: { state.htIsConga.toggle() }) {
                    paramKnob808(label: "TUN", value: state.controlBinding(\.htTune), publisher: state.$htTune.eraseToAnyPublisher(), diameter: 10, defaultValue: 0.75).midiLearnParameter(.d8HtTune)
                    paramKnob808(label: "LVL", value: state.controlBinding(\.htLevel), publisher: state.$htLevel.eraseToAnyPublisher(), diameter: 12, defaultValue: 0.70).midiLearnParameter(.d8HtLevel)
                }
                
                // RS / CL
                instColShared(inst: .rimShot, isAlt: state.rsIsClaves, altName: "CL", width: 26, toggle: { state.rsIsClaves.toggle() }) {
                    paramKnob808(label: "LVL", value: state.controlBinding(\.rsLevel), publisher: state.$rsLevel.eraseToAnyPublisher(), diameter: 12, defaultValue: 0.75).midiLearnParameter(.d8RsLevel)
                }
                
                // CP / MA
                instColShared(inst: .clap, isAlt: state.cpIsMaracas, altName: "MA", width: 26, toggle: { state.cpIsMaracas.toggle() }) {
                    paramKnob808(label: "LVL", value: state.controlBinding(\.cpLevel), publisher: state.$cpLevel.eraseToAnyPublisher(), diameter: 12, defaultValue: 0.75).midiLearnParameter(.d8CpLevel)
                }
                
                // CB
                instCol(inst: .cowbell, width: 26) {
                    paramKnob808(label: "LVL", value: state.controlBinding(\.cbLevel), publisher: state.$cbLevel.eraseToAnyPublisher(), diameter: 12, defaultValue: 0.70).midiLearnParameter(.d8CbLevel)
                }
                
                // CY: Tone, Decay, Level
                instCol(inst: .cymbal, width: 36) {
                    HStack(spacing: 2) {
                        paramKnob808(label: "TON", value: state.controlBinding(\.cyTone), publisher: state.$cyTone.eraseToAnyPublisher(), diameter: 10, defaultValue: 0.70).midiLearnParameter(.d8CyTone)
                        paramKnob808(label: "DEC", value: state.controlBinding(\.cyDecay), publisher: state.$cyDecay.eraseToAnyPublisher(), diameter: 10, defaultValue: 0.55).midiLearnParameter(.d8CyDecay)
                    }
                    paramKnob808(label: "LEVEL", value: state.controlBinding(\.cyLevel), publisher: state.$cyLevel.eraseToAnyPublisher(), diameter: 12, defaultValue: 0.70).midiLearnParameter(.d8CyLevel)
                }
                
                // OH: Decay, Level
                instCol(inst: .openHiHat, width: 28) {
                    paramKnob808(label: "DEC", value: state.controlBinding(\.ohDecay), publisher: state.$ohDecay.eraseToAnyPublisher(), diameter: 10, defaultValue: 0.65).midiLearnParameter(.d8OhDecay)
                    paramKnob808(label: "LVL", value: state.controlBinding(\.ohLevel), publisher: state.$ohLevel.eraseToAnyPublisher(), diameter: 12, defaultValue: 0.75).midiLearnParameter(.d8OhLevel)
                }
                
                // CH: Level
                instCol(inst: .closedHiHat, width: 26) {
                    paramKnob808(label: "LVL", value: state.controlBinding(\.chLevel), publisher: state.$chLevel.eraseToAnyPublisher(), diameter: 12, defaultValue: 0.75).midiLearnParameter(.d8ChLevel)
                }
                
                Spacer()
                
                // Sound selector rotary dial
                VStack(spacing: 6) {
                    soundSelectorDial
                    CompactEditorToggle(title: "Raster", expanded: $editorExpanded)
                }
            }
            .padding(.top, 3)
            .padding(.horizontal, 4)
            
            Spacer()
            
            CompactStepPagePicker(page: $stepPage)
            // 16 Colorful Step Keys (4 Red, 4 Orange, 4 Yellow, 4 White)
            HStack(spacing: 2) {
                ForEach(0..<16, id: \.self) { s in
                    stepKey808(index: stepPage * 16 + s)
                }
            }
            .padding(.bottom, 5)
        }
        .frame(width: 658)
        .background(
            LinearGradient(
                colors: [Color(red: 0.28, green: 0.25, blue: 0.22), Color(red: 0.18, green: 0.16, blue: 0.14)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }
    
    private func paramKnob808(label: String, value: Binding<Float>, publisher: AnyPublisher<Float, Never>, diameter: CGFloat = 11, defaultValue: Float = 0.5) -> some View {
        VStack(spacing: 0.5) {
            Text(label)
                .font(.system(size: 6.5, weight: .black, design: .monospaced))
                .foregroundColor(Color(red: 1.0, green: 0.85, blue: 0.35))
            ObservedKnob(title: "", value: value, publisher: publisher, diameter: diameter * 1.65, defaultValue: defaultValue)
        }
    }
    
    // MARK: - Instrument Column Helpers
    private func instCol<Content: View>(inst: TR808Instrument, width: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        let isSelected = state.selectedInstrument == inst.rawValue
        return VStack(spacing: 1) {
            RetroLED(isOn: isSelected, color: .red, diameter: 3.5)
            
            Button {
                state.selectedInstrument = inst.rawValue
            } label: {
                Text(inst.label)
                    .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                    .foregroundColor(isSelected ? .yellow : Color(red: 0.9, green: 0.7, blue: 0.4))
            }
            .buttonStyle(.plain)
            
            content()
        }
        .frame(width: width * 1.5)
    }
    
    private func instColShared<Content: View>(
        inst: TR808Instrument,
        isAlt: Bool,
        altName: String,
        width: CGFloat,
        toggle: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let isSelected = state.selectedInstrument == inst.rawValue
        let label = isAlt ? altName : inst.label
        return VStack(spacing: 1) {
            RetroLED(isOn: isSelected, color: .red, diameter: 3.5)
            
            Button {
                state.selectedInstrument = inst.rawValue
            } label: {
                Text(label)
                    .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                    .foregroundColor(isSelected ? .yellow : Color(red: 0.9, green: 0.7, blue: 0.4))
            }
            .buttonStyle(.plain)
            
            // Switch toggle
            Button {
                toggle()
            } label: {
                Rectangle()
                    .fill(isAlt ? Color.yellow.opacity(0.8) : Color.white.opacity(0.4))
                    .frame(width: 8, height: 4)
                    .cornerRadius(0.5)
            }
            .buttonStyle(.plain)
            
            content()
        }
        .frame(width: width * 1.5)
    }
    
    // MARK: - Rotary Instrument Dial
    private var soundSelectorDial: some View {
        let currentInst = TR808Instrument(rawValue: state.selectedInstrument) ?? .bassDrum
        return VStack(spacing: 1.5) {
            Text("INST")
                .font(.system(size: 7.5, weight: .bold))
                .foregroundColor(Color(white: 0.6))
            
            Button {
                state.selectedInstrument = (state.selectedInstrument + 1) % 12
            } label: {
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Color(white: 0.45), Color(white: 0.18)],
                                center: .center,
                                startRadius: 2,
                                endRadius: 13
                            )
                        )
                        .frame(width: 26, height: 26)
                        .overlay(Circle().stroke(Color.black, lineWidth: 1))
                        .shadow(color: .black.opacity(0.4), radius: 1, y: 1)
                    
                    // Dial pointer angle
                    let angle = Double(state.selectedInstrument) * (360.0 / 12.0) - 120.0
                    Rectangle()
                        .fill(Color(red: 1.0, green: 0.25, blue: 0.25))
                        .frame(width: 2.5, height: 8)
                        .offset(y: -5)
                        .rotationEffect(.degrees(angle))
                }
            }
            .buttonStyle(TactileKeyButtonStyle())

            
            // Illuminated active instrument badge
            Text(currentInst.label)
                .font(.system(size: 6.5, weight: .black, design: .monospaced))
                .foregroundColor(Color(red: 1.0, green: 0.85, blue: 0.2))
                .padding(.horizontal, 3)
                .padding(.vertical, 0.5)
                .background(Color.black.opacity(0.75))
                .cornerRadius(1.5)
        }
        .frame(width: 32)
    }
    
    // MARK: - 16 Colorful Step Keys
    private func stepKey808(index: Int) -> some View {
        let (keyGradient, keyTextColor): (Gradient, Color) = {
            if index % 16 < 4 {
                // 4 Roland Red
                return (Gradient(colors: [Color(red: 0.92, green: 0.24, blue: 0.24), Color(red: 0.68, green: 0.10, blue: 0.10)]), .white)
            } else if index % 16 < 8 {
                // 4 Roland Orange
                return (Gradient(colors: [Color(red: 0.98, green: 0.60, blue: 0.16), Color(red: 0.82, green: 0.38, blue: 0.08)]), .black)
            } else if index % 16 < 12 {
                // 4 Roland Yellow
                return (Gradient(colors: [Color(red: 0.98, green: 0.88, blue: 0.24), Color(red: 0.85, green: 0.70, blue: 0.10)]), .black)
            } else {
                // 4 Roland Cream White
                return (Gradient(colors: [Color(white: 0.96), Color(white: 0.78)]), .black)
            }
        }()
        
        let isStepActive = state.currentPattern.isStepTriggered(instrument: state.selectedInstrument, step: index)
        
        return VStack(spacing: 1.5) {
            // Dual LEDs: Runner on top, Step Active below
            HStack(spacing: 2) {
                PlaybackLED(playback:playback,step:index,color:.red,diameter:3.5)
                RetroLED(isOn: isStepActive, color: .yellow, diameter: 3.5)
            }
            
            Button {
                state.toggleStepForSelectedInstrument(step: index)
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(LinearGradient(gradient: keyGradient, startPoint: .top, endPoint: .bottom))
                        .frame(width: 36, height: 25)
                        .overlay(
                            RoundedRectangle(cornerRadius: 2)
                                .stroke(isStepActive ? Color.white : Color.black.opacity(0.55), lineWidth: isStepActive ? 1.0 : 0.5)
                        )
                        .shadow(color: .black.opacity(0.4), radius: 0.8, y: 1)
                    
                    Text("\(index + 1)")
                        .font(.system(size: 6.5, weight: .black, design: .monospaced))
                        .foregroundColor(keyTextColor.opacity(0.85))
                }
            }
            .buttonStyle(TactileKeyButtonStyle())
            .disabled(index >= state.currentPattern.stepCount)
        }
    }
    
    // MARK: - Mixer Strip
    private var mixerStrip: some View {
        VStack(spacing: 2) {
            HStack(spacing: 3) {
                Button {
                    state.isMixOn.toggle()
                } label: {
                    HStack(spacing: 2) {
                        Circle()
                            .fill(state.isMixOn ? Color(red: 0.18, green: 0.95, blue: 0.42) : Color(white: 0.25))
                            .frame(width: 5, height: 5)
                            .shadow(color: state.isMixOn ? Color(red: 0.18, green: 0.95, blue: 0.42).opacity(0.8) : .clear, radius: 2)
                        Text("MIX")
                            .font(.system(size: 7, weight: .black, design: .monospaced))
                            .foregroundColor(state.isMixOn ? Color(white: 0.9) : Color.gray)
                    }
                    .frame(width: 28, height: 14)
                }
                .buttonStyle(.plain)
                
                MIDITargetButton(unit: 2)
            }
            .padding(.top, 4)
            
            ObservedKnob(title: "PAN", value: state.controlBinding(\.pan), publisher: state.$pan.eraseToAnyPublisher(), diameter: 16, defaultValue: 0.5).midiLearnParameter(.d8Pan)
            
            // FX routing toggle buttons: DIST, PCF, COMP
            HStack(spacing: 2) {
                miniFxToggle808(title: "DIST", isOn: state.controlBinding(\.distOn))
                miniFxToggle808(title: "PCF", isOn: state.controlBinding(\.pcfOn))
                miniFxToggle808(title: "COMP", isOn: state.controlBinding(\.compOn))
            }
            
            HStack(alignment: .bottom, spacing: 2) {
                ObservedKnob(title: "DLY", value: state.controlBinding(\.delaySend), publisher: state.$delaySend.eraseToAnyPublisher(), diameter: 14, defaultValue: 0.0).midiLearnParameter(.d8DelaySend)
                ObservedFader(title: "", value: state.controlBinding(\.volume), publisher: state.$volume.eraseToAnyPublisher(), height: 42).midiLearnParameter(.d8Volume)
            }
            .padding(.bottom, 2)
        }
        .frame(width: 72)
        .background(Color(red: 0.24, green: 0.22, blue: 0.20))
    }
    
    private func miniFxToggle808(title: String, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            VStack(spacing: 1) {
                RetroLED(isOn: isOn.wrappedValue, color: .yellow, diameter: 3.5)
                Text(title)
                    .font(.system(size: 4.5, weight: .bold, design: .monospaced))
                    .foregroundColor(isOn.wrappedValue ? .yellow : Color(white: 0.5))
            }
            .frame(width: 18, height: 13)
            .background(Color(white: 0.15))
            .cornerRadius(1)
        }
        .buttonStyle(.plain)
    }
}
