import RedbirdCore
import SwiftUI
import Combine

/// Authentic Acid Bass Synthesizer Unit matching Redbird / Redbird specifications
public struct TB303UnitView: View {
    @Binding private var editorExpanded: Bool
    @State private var stepPage = 0
    public let state: TB303State
    @StateObject private var presentation: RackPresentationObserver
    public let clock: SequencerClock
    public let playback: PlaybackIndicator
    public let unitNumber: Int
    public let onPreviewNote: (Int, Bool) -> Void
    
    public init(
        state: TB303State,
        clock: SequencerClock,
        playback: PlaybackIndicator,
        unitNumber: Int = 1,
        editorExpanded: Binding<Bool> = .constant(false),
        onPreviewNote: @escaping (Int, Bool) -> Void
    ) {
        _editorExpanded = editorExpanded
        self.state = state
        _presentation=StateObject(wrappedValue:RackPresentationObserver.bass(state))
        self.clock = clock; self.playback=playback
        self.unitNumber = unitNumber
        self.onPreviewNote = onPreviewNote
    }
    
    public var body: some View {
        let _ = presentation
        HStack(spacing: 0) {
            // MARK: 1. Left Pattern Selector Column
            patternSelectorColumn
                .frame(width: 76)
            
            Divider().background(Color.black)
            
            // MARK: 2. Center Acid Bass Faceplate
            centerSynthSection
                .frame(width: 658)
                .overlay(alignment: .topLeading) {
                    Text("SYNTH \(unitNumber)").font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color.black.opacity(0.45)).padding(10).allowsHitTesting(false)
                }
            
            Divider().background(Color.black)
            
            // MARK: 3. Right Mixer Strip
            mixerStripSection
                .frame(width: 72)
        }
        .onReceive(state.$editStepIndex) { stepPage = max(0, min(3, $0 / 16)) }
        .frame(height: 124)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.83, green: 0.83, blue: 0.84),
                    Color(red: 0.74, green: 0.74, blue: 0.75),
                    Color(red: 0.80, green: 0.80, blue: 0.81),
                    Color(red: 0.71, green: 0.71, blue: 0.72)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .overlay(Rectangle().stroke(Color.black.opacity(0.85), lineWidth: 1))
    }
    
    // MARK: - Pattern Selector Column
    private var patternSelectorColumn: some View {
        VStack(spacing: 2) {
            // "PATTERN" Header with LED
            HStack(spacing: 3) {
                RetroLED(isOn: true, color: .red, diameter: 4.5)
                Text("PATTERN")
                    .font(.system(size: 7.5, weight: .black, design: .monospaced))
                    .foregroundColor(Color(red: 0.8, green: 0.1, blue: 0.1))
            }
            .padding(.top, 4)
            
            // 8 Pattern Buttons (2 rows of 4)
            VStack(spacing: 2) {
                HStack(spacing: 2) {
                    ForEach(0..<4, id: \.self) { idx in
                        patternSelectButton(index: idx, label: "\(idx + 1)")
                    }
                }
                HStack(spacing: 2) {
                    ForEach(4..<8, id: \.self) { idx in
                        patternSelectButton(index: idx, label: "\(idx + 1)")
                    }
                }
            }
            
            // Bank A, B, C, D
            VStack(spacing: 1) {
                Text("BANK")
                    .font(.system(size: 6, weight: .bold, design: .monospaced))
                    .foregroundColor(Color(white: 0.2))
                
                HStack(spacing: 2) {
                    ForEach(0..<4, id: \.self) { b in
                        let bankLetter = ["A", "B", "C", "D"][b]
                        bankSelectButton(bankIndex: b, label: bankLetter)
                    }
                }
            }
            
            // Shuffle & Steps Display
            HStack(spacing: 3) {
                VStack(spacing: 1) {
                    Text("SHUF")
                        .font(.system(size: 5, weight: .bold, design: .monospaced))
                        .foregroundColor(Color(white: 0.25))
                    ShuffleButton(clock:clock)
                }
                
                VStack(spacing: 1) {
                    Text("STEPS")
                        .font(.system(size: 5, weight: .bold, design: .monospaced))
                        .foregroundColor(Color(white: 0.25))
                    HStack(spacing: 1) {
                        Button {
                            state.resizeCurrentPattern(steps: state.displayedStepCount - 1, bpm: clock.bpm)
                        } label: {
                            Text("◀")
                                .font(.system(size: 6))
                                .foregroundColor(Color(white: 0.3))
                        }
                        .buttonStyle(.plain)
                        
                        LEDDisplay(text: String(format: "%02d", state.displayedStepCount), digitCount: 2, fontSize: 10)
                        
                        Button {
                            state.resizeCurrentPattern(steps: state.displayedStepCount + 1, bpm: clock.bpm)
                        } label: {
                            Text("▶")
                                .font(.system(size: 6))
                                .foregroundColor(Color(white: 0.3))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            
            // Pattern Edit Actions (Randomize, Clear, Copy, Paste)
            HStack(spacing: 2) {
                Button {
                    state.randomizeCurrentPattern()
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
                .help("Randomize Acid Pattern")
                
                Button {
                    state.clearCurrentPattern()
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
                    if let copied = PatternClipboard.shared.copiedTB303 {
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
    }
    
    private func patternSelectButton(index: Int, label: String) -> some View {
        StepKeyButton(
            label: label,
            isLedOn: state.selectedPatternInBank == index,
            ledColor: .red,
            width: 15,
            height: 14
        ) {
            state.selectedPatternInBank = index
        }
    }
    
    private func bankSelectButton(bankIndex: Int, label: String) -> some View {
        StepKeyButton(
            label: label,
            isLedOn: state.selectedBank == bankIndex,
            ledColor: .red,
            width: 15,
            height: 13
        ) {
            state.selectedBank = bankIndex
        }
    }
    
    // MARK: - Center Acid Bass Synthesizer Section
    private var centerSynthSection: some View {
        VStack(spacing: 3) {
            // TOP ROW: Waveform switch + 6 Knobs + Edit Step LED display
            HStack(alignment: .center, spacing: 6) {
                // Waveform Rocker Switch (Saw / Square)
                VStack(spacing: 2) {
                    SynthEngineSelector(state: state, kind: state.engineKind)
                    
                    if state.engineKind == .tb303 {
                    Button {
                        state.waveform = (state.waveform == .sawtooth) ? .square : .sawtooth
                    } label: {
                        HStack(spacing: 4) {
                            Text("⩘")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(state.waveform == .sawtooth ? .black : Color(white: 0.5))
                            
                            Rectangle()
                                .fill(Color(white: 0.3))
                                .frame(width: 1, height: 10)
                            
                            Text("⎍")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(state.waveform == .square ? .black : Color(white: 0.5))
                        }
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 2)
                                .fill(Color(white: 0.85))
                                .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color(white: 0.4), lineWidth: 0.5))
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    } else {
                        Text(state.engineKind == .junoDCO ? "DCO" : state.engineKind == .fm2 ? "2 OP" : "OSC")
                            .font(.system(size:9,weight:.bold,design:.monospaced))
                            .foregroundColor(Color(white:0.3))
                    }
                }
                .frame(width: 58)
                
                // 6 Classic Acid Bass Knobs
                ObservedKnob(title: "TUNE", value: state.controlBinding(\.tune), publisher: state.$tune.eraseToAnyPublisher(), diameter: 28, defaultValue: 0.5, valueFormatter: { state.engineKind == .tb303 ? OriginalInstrumentControls.bassTuningText($0) : String(format:"%+.1f st",($0 - 0.5)*24) }).midiLearnParameter(state.unitId == 1 ? .s1Tune : .s2Tune)
                ObservedKnob(title: "CUTOFF", value: state.controlBinding(\.cutoff), publisher: state.$cutoff.eraseToAnyPublisher(), diameter: 28, defaultValue: 0.5).midiLearnParameter(state.unitId == 1 ? .s1Cutoff : .s2Cutoff)
                ObservedKnob(title: "RESO", value: state.controlBinding(\.resonance), publisher: state.$resonance.eraseToAnyPublisher(), diameter: 28, defaultValue: 0.5).midiLearnParameter(state.unitId == 1 ? .s1Resonance : .s2Resonance)
                ObservedKnob(title: "ENV.MOD", value: state.controlBinding(\.envMod), publisher: state.$envMod.eraseToAnyPublisher(), diameter: 28, defaultValue: 0.5).midiLearnParameter(state.unitId == 1 ? .s1EnvMod : .s2EnvMod)
                ObservedKnob(title: "DECAY", value: state.controlBinding(\.decay), publisher: state.$decay.eraseToAnyPublisher(), diameter: 28, defaultValue: 0.5).midiLearnParameter(state.unitId == 1 ? .s1Decay : .s2Decay)
                ObservedKnob(title: state.engineKind == .tb303 ? "ACCENT" : "VOICE LVL", value: state.controlBinding(\.accent), publisher: state.$accent.eraseToAnyPublisher(), diameter: 28, defaultValue: 0.5).midiLearnParameter(state.unitId == 1 ? .s1Accent : .s2Accent)
                
                // EDIT STEP LED display
                VStack(spacing: 1) {
                    Text("EDIT STEP")
                        .font(.system(size: 5.5, weight: .bold, design: .monospaced))
                        .foregroundColor(Color(white: 0.2))
                    
                    LEDDisplay(text: String(format: "%02d", state.editStepIndex + 1), digitCount: 2, fontSize: 11)
                    CompactEditorToggle(title: "Piano", expanded: $editorExpanded)
                }
                .frame(width: 58)
            }
            .padding(.top, 3)
            .padding(.horizontal, 4)
            
            // MIDDLE ROW: Pitch Mode, Clear, Mini-Keyboard, Modifiers, Step Navigation
            HStack(spacing: 5) {
                // Left Column: PITCH MODE & CLEAR
                VStack(spacing: 3) {
                    StepKeyButton(label: "PITCH", isLedOn: state.isPitchMode, width: 28, height: 18) {
                        state.togglePitchMode()
                    }
                    StepKeyButton(label: "CLEAR", isLedOn: false, width: 28, height: 18) {
                        state.clearCurrentPattern()
                    }
                }
                
                // Center: 13-Key Mini Keyboard
                LiveBassKeyboard(state:state,playback:playback) { selectedNote in
                    // Note programming: only advances step if Pitch Mode is explicitly enabled!
                    let audition = state.setPitchForCurrentStep(selectedNote)
                    onPreviewNote(audition.midiNoteNumber, audition.isAccent)
                }
                
                // Right: Redbird Modifiers & Step Navigation
                VStack(spacing: 3) {
                    // Top Modifier Row: DOWN, UP, ACC, SLI, BACK
                    HStack(spacing: 2) {
                        StepKeyButton(label: "DOWN", isLedOn: state.currentEditStep.isDown, width: 22, height: 18) {
                            state.toggleDownForCurrentStep()
                        }
                        StepKeyButton(label: "UP", isLedOn: state.currentEditStep.isUp, width: 20, height: 18) {
                            state.toggleUpForCurrentStep()
                        }
                        StepKeyButton(label: "ACC", isLedOn: state.currentEditStep.isAccent, width: 20, height: 18) {
                            state.toggleAccentForCurrentStep()
                        }
                        StepKeyButton(label: "SLI", isLedOn: state.currentEditStep.isSlide, width: 20, height: 18) {
                            state.toggleSlideForCurrentStep()
                        }
                        StepKeyButton(label: "BACK", isLedOn: false, width: 24, height: 18) {
                            state.advanceStep(forward: false)
                        }
                    }
                    
                    // Bottom Row: NOTE / REST toggle & STEP button
                    HStack(spacing: 4) {
                        Button {
                            state.toggleRestForCurrentStep()
                        } label: {
                            HStack(spacing: 3) {
                                RetroLED(isOn: !state.currentEditStep.isRest, color: .red, diameter: 4.5)
                                Text("NOTE")
                                    .font(.system(size: 6, weight: .bold, design: .monospaced))
                                    .foregroundColor(Color(white: 0.15))
                                
                                Text("/")
                                    .font(.system(size: 6, weight: .bold))
                                    .foregroundColor(Color(white: 0.4))
                                
                                Text("REST")
                                    .font(.system(size: 6, weight: .bold, design: .monospaced))
                                    .foregroundColor(Color(white: 0.15))
                                RetroLED(isOn: state.currentEditStep.isRest, color: .yellow, diameter: 4.5)
                            }
                            .padding(.horizontal, 4)
                            .frame(height: 18)
                            .background(
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(LinearGradient(colors: [Color(white: 0.92), Color(white: 0.78)], startPoint: .top, endPoint: .bottom))
                                    .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color(white: 0.35), lineWidth: 0.5))
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        
                        StepKeyButton(label: "STEP", isLedOn: false, width: 28, height: 18) {
                            state.advanceStep(forward: true)
                        }
                    }
                }
            }
            .padding(.horizontal, 4)
            
            CompactStepPagePicker(page: $stepPage)
            // BOTTOM ROW: 16 Direct Step Jump LEDs (Click to jump directly to any step)
            HStack(spacing: 2) {
                ForEach(0..<16, id: \.self) { local in
                    let s = stepPage * 16 + local
                    let isEditingThisStep = (state.editStepIndex == s)
                    
                    Button {
                        guard s < state.currentPattern.stepCount else { return }
                        state.editStepIndex = s
                        let step = state.currentPattern.steps[s]
                        if !step.isRest {
                            onPreviewNote(step.midiNoteNumber, step.isAccent)
                        }
                    } label: {
                        VStack(spacing: 1) {
                            PlaybackLED(playback:playback,step:s,color:s%4 == 0 ? .yellow : .red,diameter:4)
                            
                            // Small step marker bar: Red when selected for editing, grey otherwise
                            Rectangle()
                                .fill(isEditingThisStep ? Color(red: 0.9, green: 0.15, blue: 0.15) : Color(white: 0.4))
                                .frame(width: 14, height: isEditingThisStep ? 2.5 : 1.5)
                        }
                        .frame(width: 16, height: 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.bottom, 3)
        }
    }
    
    // MARK: - Right Mixer Strip
    private var mixerStripSection: some View {
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                Button { state.isMixOn.toggle() } label: {
                    HStack(spacing: 2) {
                        Circle()
                            .fill(state.isMixOn ? Color(red: 0.18, green: 0.95, blue: 0.42) : Color(white: 0.3))
                            .frame(width: 5, height: 5)
                            .shadow(color: state.isMixOn ? Color(red: 0.18, green: 0.95, blue: 0.42).opacity(0.8) : .clear, radius: 2)
                        Text("MIX").font(.system(size: 7, weight: .black, design: .monospaced))
                            .foregroundColor(state.isMixOn ? Color(white: 0.1) : Color.gray)
                    }
                    .frame(width: 28, height: 14)
                }.buttonStyle(.plain)
                MIDITargetButton(unit: unitNumber - 1)
            }.padding(.top, 4)

            // PAN knob
            ObservedKnob(title: "PAN", value: state.controlBinding(\.pan), publisher: state.$pan.eraseToAnyPublisher(), diameter: 16, defaultValue: 0.5).midiLearnParameter(state.unitId == 1 ? .s1Pan : .s2Pan)
            
            // FX routing toggle buttons: DIST, PCF, COMP
            HStack(spacing: 2) {
                miniFxToggle(title: "DIST", isOn: state.controlBinding(\.distOn))
                miniFxToggle(title: "PCF", isOn: state.controlBinding(\.pcfOn))
                miniFxToggle(title: "COMP", isOn: state.controlBinding(\.compOn))
            }
            
            // DELAY Send knob & Volume Fader
            HStack(alignment: .bottom, spacing: 2) {
                ObservedKnob(title: "DLY", value: state.controlBinding(\.delaySend), publisher: state.$delaySend.eraseToAnyPublisher(), diameter: 14, defaultValue: 0.0).midiLearnParameter(state.unitId == 1 ? .s1DelaySend : .s2DelaySend)
                ObservedFader(title: "", value: state.controlBinding(\.volume), publisher: state.$volume.eraseToAnyPublisher(), height: 44).midiLearnParameter(state.unitId == 1 ? .s1Volume : .s2Volume)
            }
            .padding(.bottom, 3)
        }
    }
    
    private func miniFxToggle(title: String, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            VStack(spacing: 1) {
                RetroLED(isOn: isOn.wrappedValue, color: .yellow, diameter: 3.5)
                Text(title)
                    .font(.system(size: 4.5, weight: .bold, design: .monospaced))
                    .foregroundColor(Color(white: 0.2))
            }
            .padding(1)
            .background(RoundedRectangle(cornerRadius: 1.5).fill(Color(white: 0.85)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
