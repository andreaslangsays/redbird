import RedbirdCore
import SwiftUI
import Combine

/// Authentic Drum 2 Rhythm Composer Rack Unit
public struct TR909UnitView: View {
    @Binding private var editorExpanded: Bool
    @State private var stepPage = 0
    public let state: TR909State
    @StateObject private var presentation: RackPresentationObserver
    public let clock: SequencerClock
    public let playback: PlaybackIndicator
    
    public init(state: TR909State, clock: SequencerClock, playback: PlaybackIndicator, editorExpanded: Binding<Bool> = .constant(false)) {
        _editorExpanded = editorExpanded
        self.state = state
        _presentation=StateObject(wrappedValue:RackPresentationObserver.drums909(state))
        self.clock = clock;self.playback=playback
    }
    
    public var body: some View {
        let _ = presentation
        HStack(spacing: 0) {
            // Pattern Selector Column (909 style)
            patternSelectorColumn
            
            Divider().background(Color.black)
            
            // Center Drum 2 Drum Controls & Step Matrix
            drumControlsAndMatrix
            
            Divider().background(Color.black)
            
            // Mixer Strip for 909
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
                Text("Drum 2")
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
                    .foregroundColor(Color(white: 0.25))
                HStack(spacing: 1) {
                    Button {
                        var pat = state.currentPattern
                        pat.stepCount = max(1, pat.stepCount - 1)
                        state.currentPattern = pat
                    } label: {
                        Text("◀")
                            .font(.system(size: 6))
                            .foregroundColor(Color(white: 0.25))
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
                            .foregroundColor(Color(white: 0.25))
                    }
                    .buttonStyle(.plain)
                }
            }
            
            // Pattern Edit Actions (Randomize, Clear, Copy, Paste)
            HStack(spacing: 2) {
                Button {
                    PatternOperations.randomizeTR909(pattern: &state.currentPattern)
                } label: {
                    Text("RND")
                        .font(.system(size: 5.5, weight: .bold, design: .monospaced))
                        .frame(width: 16, height: 11)
                        .background(Color(white: 0.85))
                        .foregroundColor(Color.black)
                        .cornerRadius(1.5)
                        .overlay(RoundedRectangle(cornerRadius: 1.5).stroke(Color.black.opacity(0.4), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
                .help("Randomize 909 Beat")
                
                Button {
                    PatternOperations.clearTR909(pattern: &state.currentPattern)
                } label: {
                    Text("CLR")
                        .font(.system(size: 5.5, weight: .bold, design: .monospaced))
                        .frame(width: 16, height: 11)
                        .background(Color(white: 0.85))
                        .foregroundColor(Color.black)
                        .cornerRadius(1.5)
                        .overlay(RoundedRectangle(cornerRadius: 1.5).stroke(Color.black.opacity(0.4), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
                .help("Clear Pattern")
                
                Button {
                    PatternClipboard.shared.copy(state.currentPattern)
                } label: {
                    Text("CPY")
                        .font(.system(size: 5.5, weight: .bold, design: .monospaced))
                        .frame(width: 16, height: 11)
                        .background(Color(white: 0.85))
                        .foregroundColor(Color.black)
                        .cornerRadius(1.5)
                        .overlay(RoundedRectangle(cornerRadius: 1.5).stroke(Color.black.opacity(0.4), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
                .help("Copy Pattern")
                
                Button {
                    if let copied = PatternClipboard.shared.copiedTR909 {
                        state.currentPattern = copied
                    }
                } label: {
                    Text("PST")
                        .font(.system(size: 5.5, weight: .bold, design: .monospaced))
                        .frame(width: 16, height: 11)
                        .background(Color(white: 0.85))
                        .foregroundColor(Color.black)
                        .cornerRadius(1.5)
                        .overlay(RoundedRectangle(cornerRadius: 1.5).stroke(Color.black.opacity(0.4), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
                .help("Paste Pattern")
            }
            .padding(.bottom, 2)
        }
        .frame(width: 76)
        .background(Color(white: 0.78))
    }
    
    // MARK: - Drum Controls and Step Matrix
    private var drumControlsAndMatrix: some View {
        VStack(spacing: 2) {
            // Instrument Knobs row
            HStack(alignment: .top, spacing: 2.5) {
                // AC
                instCol909(inst: .accent, width: 24) {
                    paramKnob909(label: "ACC", value: state.controlBinding(\.accentLevel), publisher: state.$accentLevel.eraseToAnyPublisher(), diameter: 12, defaultValue: 0.58).midiLearnParameter(.d9AccentLevel)
                }
                
                // BD: Tune, Attack, Decay, Level
                instCol909(inst: .bassDrum, width: 40) {
                    HStack(spacing: 1.5) {
                        paramKnob909(label: "TUN", value: state.controlBinding(\.bdtune), publisher: state.$bdtune.eraseToAnyPublisher(), diameter: 9.5, defaultValue: 0.50).midiLearnParameter(.d9Bdtune)
                        paramKnob909(label: "ATK", value: state.controlBinding(\.bdAttack), publisher: state.$bdAttack.eraseToAnyPublisher(), diameter: 9.5, defaultValue: 0.65).midiLearnParameter(.d9BdAttack)
                        paramKnob909(label: "DEC", value: state.controlBinding(\.bdDecay), publisher: state.$bdDecay.eraseToAnyPublisher(), diameter: 9.5, defaultValue: 0.55).midiLearnParameter(.d9BdDecay)
                    }
                    paramKnob909(label: "LEVEL", value: state.controlBinding(\.bdLevel), publisher: state.$bdLevel.eraseToAnyPublisher(), diameter: 12, defaultValue: 0.85).midiLearnParameter(.d9BdLevel)
                }
                
                // SD: Tune, Tone, Snappy, Level
                instCol909(inst: .snareDrum, width: 40) {
                    HStack(spacing: 1.5) {
                        paramKnob909(label: "TUN", value: state.controlBinding(\.sdTune), publisher: state.$sdTune.eraseToAnyPublisher(), diameter: 9.5, defaultValue: 0.50).midiLearnParameter(.d9SdTune)
                        paramKnob909(label: "TON", value: state.controlBinding(\.sdTone), publisher: state.$sdTone.eraseToAnyPublisher(), diameter: 9.5, defaultValue: 0.55).midiLearnParameter(.d9SdTone)
                        paramKnob909(label: "SNP", value: state.controlBinding(\.sdSnappy), publisher: state.$sdSnappy.eraseToAnyPublisher(), diameter: 9.5, defaultValue: 0.65).midiLearnParameter(.d9SdSnappy)
                    }
                    paramKnob909(label: "LEVEL", value: state.controlBinding(\.sdLevel), publisher: state.$sdLevel.eraseToAnyPublisher(), diameter: 12, defaultValue: 0.80).midiLearnParameter(.d9SdLevel)
                }
                
                // LT: Tune, Decay, Level
                instCol909(inst: .lowTom, width: 30) {
                    HStack(spacing: 1.5) {
                        paramKnob909(label: "TUN", value: state.controlBinding(\.ltTune), publisher: state.$ltTune.eraseToAnyPublisher(), diameter: 9.5, defaultValue: 0.50).midiLearnParameter(.d9LtTune)
                        paramKnob909(label: "DEC", value: state.controlBinding(\.ltDecay), publisher: state.$ltDecay.eraseToAnyPublisher(), diameter: 9.5, defaultValue: 0.50).midiLearnParameter(.d9LtDecay)
                    }
                    paramKnob909(label: "LEVEL", value: state.controlBinding(\.ltLevel), publisher: state.$ltLevel.eraseToAnyPublisher(), diameter: 12, defaultValue: 0.70).midiLearnParameter(.d9LtLevel)
                }
                
                // MT: Tune, Decay, Level
                instCol909(inst: .midTom, width: 30) {
                    HStack(spacing: 1.5) {
                        paramKnob909(label: "TUN", value: state.controlBinding(\.mtTune), publisher: state.$mtTune.eraseToAnyPublisher(), diameter: 9.5, defaultValue: 0.50).midiLearnParameter(.d9MtTune)
                        paramKnob909(label: "DEC", value: state.controlBinding(\.mtDecay), publisher: state.$mtDecay.eraseToAnyPublisher(), diameter: 9.5, defaultValue: 0.50).midiLearnParameter(.d9MtDecay)
                    }
                    paramKnob909(label: "LEVEL", value: state.controlBinding(\.mtLevel), publisher: state.$mtLevel.eraseToAnyPublisher(), diameter: 12, defaultValue: 0.70).midiLearnParameter(.d9MtLevel)
                }
                
                // HT: Tune, Decay, Level
                instCol909(inst: .hiTom, width: 30) {
                    HStack(spacing: 1.5) {
                        paramKnob909(label: "TUN", value: state.controlBinding(\.htTune), publisher: state.$htTune.eraseToAnyPublisher(), diameter: 9.5, defaultValue: 0.50).midiLearnParameter(.d9HtTune)
                        paramKnob909(label: "DEC", value: state.controlBinding(\.htDecay), publisher: state.$htDecay.eraseToAnyPublisher(), diameter: 9.5, defaultValue: 0.50).midiLearnParameter(.d9HtDecay)
                    }
                    paramKnob909(label: "LEVEL", value: state.controlBinding(\.htLevel), publisher: state.$htLevel.eraseToAnyPublisher(), diameter: 12, defaultValue: 0.70).midiLearnParameter(.d9HtLevel)
                }
                
                // RS: Level
                instCol909(inst: .rimShot, width: 22) {
                    paramKnob909(label: "LEVEL", value: state.controlBinding(\.rsLevel), publisher: state.$rsLevel.eraseToAnyPublisher(), diameter: 12, defaultValue: 0.75).midiLearnParameter(.d9RsLevel)
                }
                
                // CP: Level
                instCol909(inst: .clap, width: 22) {
                    paramKnob909(label: "LEVEL", value: state.controlBinding(\.cpLevel), publisher: state.$cpLevel.eraseToAnyPublisher(), diameter: 12, defaultValue: 0.75).midiLearnParameter(.d9CpLevel)
                }
                
                // CH & OH: Shared level + Decays
                instCol909(inst: .closedHiHat, width: 34) {
                    HStack(spacing: 1.5) {
                        paramKnob909(label: "CH.D", value: state.controlBinding(\.chDecay), publisher: state.$chDecay.eraseToAnyPublisher(), diameter: 9.5, defaultValue: 0.50).midiLearnParameter(.d9ChDecay)
                        paramKnob909(label: "OH.D", value: state.controlBinding(\.ohDecay), publisher: state.$ohDecay.eraseToAnyPublisher(), diameter: 9.5, defaultValue: 0.65).midiLearnParameter(.d9OhDecay)
                    }
                    paramKnob909(label: "LEVEL", value: state.controlBinding(\.hhLevel), publisher: state.$hhLevel.eraseToAnyPublisher(), diameter: 12, defaultValue: 0.75).midiLearnParameter(.d9HhLevel)
                }
                
                // CC: Tune, Level
                instCol909(inst: .crashCymbal, width: 26) {
                    paramKnob909(label: "TUNE", value: state.controlBinding(\.ccTune), publisher: state.$ccTune.eraseToAnyPublisher(), diameter: 9.5, defaultValue: 0.50).midiLearnParameter(.d9CcTune)
                    paramKnob909(label: "LEVEL", value: state.controlBinding(\.ccLevel), publisher: state.$ccLevel.eraseToAnyPublisher(), diameter: 12, defaultValue: 0.75).midiLearnParameter(.d9CcLevel)
                }
                
                // RC: Tune, Level
                instCol909(inst: .rideCymbal, width: 26) {
                    paramKnob909(label: "TUNE", value: state.controlBinding(\.rcTune), publisher: state.$rcTune.eraseToAnyPublisher(), diameter: 9.5, defaultValue: 0.50).midiLearnParameter(.d9RcTune)
                    paramKnob909(label: "LEVEL", value: state.controlBinding(\.rcLevel), publisher: state.$rcLevel.eraseToAnyPublisher(), diameter: 12, defaultValue: 0.75).midiLearnParameter(.d9RcLevel)
                }
                
                Spacer()
                
                // Flam Button & Flam Knob Column
                VStack(spacing: 1.5) {
                    Button {
                        state.flamButtonActive.toggle()
                    } label: {
                        VStack(spacing: 1) {
                            RetroLED(isOn: state.flamButtonActive, color: .orange, diameter: 4)
                            Text("FLAM")
                                .font(.system(size: 7.5, weight: .black, design: .monospaced))
                                .foregroundColor(state.flamButtonActive ? Color(red: 0.95, green: 0.45, blue: 0.0) : Color(white: 0.25))
                        }
                        .frame(width: 26, height: 16)
                        .background(
                            LinearGradient(
                                colors: [Color(white: 0.92), Color(white: 0.78)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay(RoundedRectangle(cornerRadius: 1.5).stroke(Color.black.opacity(0.4), lineWidth: 0.5))
                        .shadow(color: .black.opacity(0.3), radius: 0.6, y: 1)
                    }
                    .buttonStyle(TactileKeyButtonStyle())

                    
                    paramKnob909(label: "TIME", value: state.controlBinding(\.flamTime), publisher: state.$flamTime.eraseToAnyPublisher(), diameter: 12, defaultValue: 0.40).midiLearnParameter(.d9FlamTime)
                    CompactEditorToggle(title: "Raster", expanded: $editorExpanded)
                }
                .frame(width: 58)
            }
            .padding(.top, 3)
            .padding(.horizontal, 4)
            
            Spacer()
            
            CompactStepPagePicker(page: $stepPage)
            // 16 Cream 909 Step Keys
            HStack(spacing: 2) {
                ForEach(0..<16, id: \.self) { s in
                    stepKey909(index: stepPage * 16 + s)
                }
            }
            .padding(.bottom, 5)
        }
        .frame(width: 658)
        .background(
            LinearGradient(
                colors: [Color(red: 0.90, green: 0.88, blue: 0.84), Color(red: 0.82, green: 0.80, blue: 0.76)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }
    
    private func paramKnob909(label: String, value: Binding<Float>, publisher: AnyPublisher<Float, Never>, diameter: CGFloat = 10, defaultValue: Float = 0.5) -> some View {
        VStack(spacing: 0.5) {
            Text(label)
                .font(.system(size: 6.5, weight: .black, design: .monospaced))
                .foregroundColor(Color(white: 0.20))
            ObservedKnob(title: "", value: value, publisher: publisher, diameter: diameter * 1.65, defaultValue: defaultValue)
        }
    }
    
    // MARK: - Instrument Column Helper
    private func instCol909<Content: View>(inst: TR909Instrument, width: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        let isSelected = state.selectedInstrument == inst.rawValue
        return VStack(spacing: 1) {
            RetroLED(isOn: isSelected, color: .red, diameter: 3.5)
            
            Button {
                state.selectedInstrument = inst.rawValue
            } label: {
                Text(inst.label)
                    .font(.system(size: 7.5, weight: .black, design: .monospaced))
                    .foregroundColor(isSelected ? .red : Color(white: 0.2))
            }
            .buttonStyle(.plain)
            
            content()
        }
        .frame(width: width * 1.5)
    }
    
    // MARK: - 16 Step Keys for 909
    private func stepKey909(index: Int) -> some View {
        let hitType = state.currentPattern.getStep(instrument: state.selectedInstrument, step: index)
        
        let (keyGradient, borderColor): (Gradient, Color) = {
            switch hitType {
            case 1:
                // Normal hit: molded cream with red edge highlight
                return (Gradient(colors: [Color(white: 0.96), Color(white: 0.82)]), Color.red.opacity(0.85))
            case 2:
                // Accented hit: amber-tinted cream with warm gold border
                return (Gradient(colors: [Color(red: 1.0, green: 0.96, blue: 0.78), Color(red: 0.96, green: 0.86, blue: 0.60)]), Color(red: 0.95, green: 0.70, blue: 0.10))
            case 3, 4:
                // Flam hit: warm orange-tinted cream
                return (Gradient(colors: [Color(red: 1.0, green: 0.90, blue: 0.74), Color(red: 0.95, green: 0.76, blue: 0.52)]), Color.orange)
            default:
                // Off: classic 909 cream molded plastic
                return (Gradient(colors: [Color(white: 0.94), Color(white: 0.82), Color(white: 0.70)]), Color(white: 0.40))
            }
        }()
        
        return VStack(spacing: 1.5) {
            // Dual LEDs: Runner on top, Hit status below
            HStack(spacing: 2) {
                PlaybackLED(playback:playback,step:index,color:.red,diameter:3.5)
                RetroLED(isOn: hitType > 0, color: (hitType >= 3) ? .orange : (hitType == 2 ? .yellow : .red), diameter: 3.5)
            }
            
            Button {
                #if os(macOS)
                let flags = NSApp.currentEvent?.modifierFlags ?? []
                let isCmd = flags.contains(.command)
                let isOpt = flags.contains(.option)
                state.handleStepClick(step: index, commandKey: isCmd, optionKey: isOpt)
                #else
                state.handleStepClick(step: index)
                #endif
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(LinearGradient(gradient: keyGradient, startPoint: .top, endPoint: .bottom))
                        .frame(width: 36, height: 25)
                        .overlay(
                            RoundedRectangle(cornerRadius: 2)
                                .stroke(borderColor, lineWidth: hitType > 0 ? 1.0 : 0.5)
                        )
                        .shadow(color: .black.opacity(0.35), radius: 0.8, y: 1)
                    
                    Text("\(index + 1)")
                        .font(.system(size: 6.5, weight: .black, design: .monospaced))
                        .foregroundColor(hitType > 0 ? Color.black : Color(white: 0.35))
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
                            .fill(state.isMixOn ? Color(red: 0.18, green: 0.95, blue: 0.42) : Color(white: 0.3))
                            .frame(width: 5, height: 5)
                            .shadow(color: state.isMixOn ? Color(red: 0.18, green: 0.95, blue: 0.42).opacity(0.8) : .clear, radius: 2)
                        Text("MIX")
                            .font(.system(size: 7, weight: .black, design: .monospaced))
                            .foregroundColor(state.isMixOn ? Color(white: 0.1) : Color.gray)
                    }
                    .frame(width: 28, height: 14)
                }
                .buttonStyle(.plain)
                
                MIDITargetButton(unit: 3)
            }
            .padding(.top, 4)
            
            ObservedKnob(title: "PAN", value: state.controlBinding(\.pan), publisher: state.$pan.eraseToAnyPublisher(), diameter: 16, defaultValue: 0.5).midiLearnParameter(.d9Pan)
            
            // FX routing toggle buttons: DIST, PCF, COMP
            HStack(spacing: 2) {
                miniFxToggle909(title: "DIST", isOn: state.controlBinding(\.distOn))
                miniFxToggle909(title: "PCF", isOn: state.controlBinding(\.pcfOn))
                miniFxToggle909(title: "COMP", isOn: state.controlBinding(\.compOn))
            }
            
            HStack(alignment: .bottom, spacing: 2) {
                ObservedKnob(title: "DLY", value: state.controlBinding(\.delaySend), publisher: state.$delaySend.eraseToAnyPublisher(), diameter: 14, defaultValue: 0.0).midiLearnParameter(.d9DelaySend)
                ObservedFader(title: "", value: state.controlBinding(\.volume), publisher: state.$volume.eraseToAnyPublisher(), height: 42).midiLearnParameter(.d9Volume)
            }
            .padding(.bottom, 2)
        }
        .frame(width: 72)
        .background(Color(white: 0.78))
    }
    
    private func miniFxToggle909(title: String, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            VStack(spacing: 1) {
                RetroLED(isOn: isOn.wrappedValue, color: .yellow, diameter: 3.5)
                Text(title)
                    .font(.system(size: 4.5, weight: .bold, design: .monospaced))
                    .foregroundColor(isOn.wrappedValue ? .red : Color(white: 0.3))
            }
            .frame(width: 18, height: 13)
            .background(Color(white: 0.70))
            .cornerRadius(1)
        }
        .buttonStyle(.plain)
    }
}
