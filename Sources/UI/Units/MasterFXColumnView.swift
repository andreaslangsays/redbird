import RedbirdCore
import SwiftUI
import Combine

public struct MasterFXColumnView: View {
    public let fxState: MasterFXState
    @StateObject private var presentation: RackPresentationObserver
    public let vuMeter: VUMeterState
    
    public init(fxState: MasterFXState, vuMeter: VUMeterState) {
        self.fxState = fxState
        _presentation=StateObject(wrappedValue:RackPresentationObserver.effects(fxState))
        self.vuMeter = vuMeter
    }
    
    public var body: some View {
        let _ = presentation
        VStack(spacing: 0) {
            // MARK: 1. MASTER SECTION (Top)
            masterSectionView
                .frame(height: 130)
            
            // MARK: 2. PCF (Pattern Controlled Filter)
            pcfSectionView
                .frame(height: 110)
            
            // MARK: 3. DELAY EFFECT
            delaySectionView
                .frame(height: 100)
            
            // MARK: 4. DISTORTION
            distSectionView
                .frame(height: 88)
            
            // MARK: 5. COMPRESSOR
            compSectionView
                .frame(height: 100)
        }
        .frame(width: 111)
        .background(Color(white: 0.18))
        .overlay(
            Rectangle()
                .stroke(Color.black, lineWidth: 1)
        )
    }
    
    // MARK: - Master Section View
    private var masterSectionView: some View {
        VStack(spacing: 2) {
            Text("MASTER")
                .font(.system(size: 7, weight: .black, design: .monospaced))
                .foregroundColor(Color(red: 0.8, green: 0.7, blue: 0.2))
                .padding(.top, 2)
            
            HStack(spacing: 4) {
                LiveMasterMeter(meter:vuMeter)

                ObservedFader(title: "", value: fxState.controlBinding(\.masterVolume), publisher: fxState.$masterVolume.eraseToAnyPublisher(), height: 74, width: 18).midiLearnParameter(.fxMasterVolume)
            }
            .padding(.horizontal, 4)
            
            Button {
                fxState.masterCompOn.toggle()
            } label: {
                HStack(spacing: 3) {
                    Text("COMP")
                        .font(.system(size: 5.5, weight: .bold, design: .monospaced))
                        .foregroundColor(Color(white: 0.2))
                    RetroLED(isOn: fxState.masterCompOn, color: .yellow, diameter: 3.5)
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 1.5)
                .background(RoundedRectangle(cornerRadius: 1.5).fill(Color(white: 0.85)))
            }
            .buttonStyle(.plain)
            .padding(.bottom, 2)
        }
        .background(
            LinearGradient(
                colors: [Color(red: 0.45, green: 0.45, blue: 0.42), Color(red: 0.30, green: 0.30, blue: 0.28)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }
    
    // MARK: - PCF Section View
    private var pcfSectionView: some View {
        VStack(spacing: 2) {
            HStack(spacing: 3) {
                Button {
                    fxState.pcfOn.toggle()
                } label: {
                    HStack(spacing: 2) {
                        RetroLED(isOn: fxState.pcfOn, color: .green, diameter: 4)
                        Text("P C F")
                            .font(.system(size: 7, weight: .black, design: .monospaced))
                            .foregroundColor(fxState.pcfOn ? Color(red: 0.2, green: 0.6, blue: 0.9) : Color(white: 0.4))
                    }
                }
                .buttonStyle(.plain)
                
                Spacer()
                
                LiveMiniMeter(meter:vuMeter,enabled:fxState.pcfOn,scale:0.8)
            }
            .padding(.horizontal, 4)
            .padding(.top, 2)
            
            HStack(spacing: 4) {
                VStack(spacing: 1) {
                    Text("PAT")
                        .font(.system(size: 5, weight: .bold))
                        .foregroundColor(Color(white: 0.3))
                    HStack(spacing: 1) {
                        Button {
                            fxState.pcfPattern = max(0, fxState.pcfPattern - 1)
                        } label: {
                            Text("◀")
                                .font(.system(size: 6))
                                .foregroundColor(Color(white: 0.6))
                                .frame(width: 8, height: 12)
                        }
                        .buttonStyle(.plain)
                        
                        LEDDisplay(text: String(format: "%02d", fxState.pcfPattern), digitCount: 2, fontSize: 9)
                        
                        Button {
                            fxState.pcfPattern = min(54, fxState.pcfPattern + 1)
                        } label: {
                            Text("▶")
                                .font(.system(size: 6))
                                .foregroundColor(Color(white: 0.6))
                                .frame(width: 8, height: 12)
                        }
                        .buttonStyle(.plain)
                    }
                }
                
                VStack(spacing: 1) {
                    Text(fxState.pcfIsBP ? "BP" : "LP")
                        .font(.system(size: 6, weight: .black))
                        .foregroundColor(Color(white: 0.2))
                    Button {
                        fxState.pcfIsBP.toggle()
                    } label: {
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(Color(white: 0.75))
                            .frame(width: 14, height: 10)
                            .overlay(RoundedRectangle(cornerRadius: 1.5).stroke(Color(white: 0.4), lineWidth: 0.5))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            
            HStack(spacing: 2) {
                sliderColumn(title: "F", value: fxState.controlBinding(\.pcfFreq), publisher: fxState.$pcfFreq.eraseToAnyPublisher()).midiLearnParameter(.fxPcfFreq)
                sliderColumn(title: "Q", value: fxState.controlBinding(\.pcfQ), publisher: fxState.$pcfQ.eraseToAnyPublisher()).midiLearnParameter(.fxPcfQ)
                sliderColumn(title: "A", value: fxState.controlBinding(\.pcfAmt), publisher: fxState.$pcfAmt.eraseToAnyPublisher()).midiLearnParameter(.fxPcfAmt)
                sliderColumn(title: "D", value: fxState.controlBinding(\.pcfDec), publisher: fxState.$pcfDec.eraseToAnyPublisher()).midiLearnParameter(.fxPcfDec)
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 2)
        }
        .background(
            LinearGradient(
                colors: [Color(red: 0.22, green: 0.28, blue: 0.35), Color(red: 0.15, green: 0.20, blue: 0.26)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }
    
    private func sliderColumn(title: String, value: Binding<Float>, publisher: AnyPublisher<Float,Never>) -> some View {
        VStack(spacing: 1) {
            Text(title)
                .font(.system(size: 5.5, weight: .bold, design: .monospaced))
                .foregroundColor(Color(white: 0.8))
            ObservedFader(title: "", value: value, publisher: publisher, height: 42, width: 16)
        }
    }
    
    // MARK: - Delay Section View
    private var delaySectionView: some View {
        VStack(spacing: 2) {
            HStack(spacing: 3) {
                Button {
                    fxState.delayOn.toggle()
                } label: {
                    HStack(spacing: 2) {
                        RetroLED(isOn: fxState.delayOn, color: .green, diameter: 4)
                        Text("DELAY")
                            .font(.system(size: 7, weight: .black, design: .monospaced))
                            .foregroundColor(fxState.delayOn ? Color(red: 0.3, green: 0.6, blue: 0.8) : Color(white: 0.4))
                    }
                }
                .buttonStyle(.plain)
                
                Spacer()
                
                LiveMiniMeter(meter:vuMeter,enabled:fxState.delayOn,scale:0.7)
            }
            .padding(.horizontal, 4)
            .padding(.top, 2)
            
            HStack(spacing: 3) {
                VStack(spacing: 1) {
                    Text("STEPS")
                        .font(.system(size: 5, weight: .bold))
                        .foregroundColor(Color(white: 0.3))
                    
                    HStack(spacing: 1) {
                        Button {
                            fxState.delaySteps = max(1, fxState.delaySteps - 1)
                        } label: {
                            Text("◀")
                                .font(.system(size: 6))
                                .foregroundColor(Color(white: 0.6))
                                .frame(width: 8, height: 12)
                        }
                        .buttonStyle(.plain)
                        
                        LEDDisplay(text: String(format: "%02d", fxState.delaySteps), digitCount: 2, fontSize: 9)
                        
                        Button {
                            fxState.delaySteps = min(16, fxState.delaySteps + 1)
                        } label: {
                            Text("▶")
                                .font(.system(size: 6))
                                .foregroundColor(Color(white: 0.6))
                                .frame(width: 8, height: 12)
                        }
                        .buttonStyle(.plain)
                    }
                }
                
                Button {
                    fxState.delayIsTriplet.toggle()
                } label: {
                    VStack(spacing: 1) {
                        Text(fxState.delayIsTriplet ? "3-LET" : "16TH")
                            .font(.system(size: 4.5, weight: .heavy, design: .monospaced))
                            .foregroundColor(Color(white: 0.2))
                        RetroLED(isOn: fxState.delayIsTriplet, color: .yellow, diameter: 3)
                    }
                    .frame(width: 22, height: 16)
                    .background(RoundedRectangle(cornerRadius: 1.5).fill(Color(white: 0.85)))
                    .overlay(RoundedRectangle(cornerRadius: 1.5).stroke(Color(white: 0.4), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
            }
            
            HStack(spacing: 6) {
                ObservedKnob(title: "PAN", value: fxState.controlBinding(\.delayPan), publisher: fxState.$delayPan.eraseToAnyPublisher(), diameter: 14, defaultValue: 0.5).midiLearnParameter(.fxDelayPan)
                ObservedKnob(title: "F.BCK", value: fxState.controlBinding(\.delayFeedback), publisher: fxState.$delayFeedback.eraseToAnyPublisher(), diameter: 14, defaultValue: 0.4).midiLearnParameter(.fxDelayFeedback)
            }
            .padding(.bottom, 2)
        }
        .background(
            LinearGradient(
                colors: [Color(red: 0.25, green: 0.30, blue: 0.36), Color(red: 0.16, green: 0.21, blue: 0.25)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }
    
    // MARK: - Distortion Section View
    private var distSectionView: some View {
        VStack(spacing: 2) {
            HStack(spacing: 3) {
                Button {
                    fxState.distOn.toggle()
                } label: {
                    HStack(spacing: 2) {
                        RetroLED(isOn: fxState.distOn, color: .green, diameter: 4)
                        Text("DIST")
                            .font(.system(size: 7, weight: .black, design: .monospaced))
                            .foregroundColor(fxState.distOn ? Color(red: 0.8, green: 0.4, blue: 0.1) : Color(white: 0.4))
                    }
                }
                .buttonStyle(.plain)
                
                Spacer()
                
                LiveMiniMeter(meter:vuMeter,enabled:fxState.distOn,scale:0.75)
            }
            .padding(.horizontal, 4)
            .padding(.top, 2)
            
            HStack(spacing: 6) {
                ObservedKnob(title: "AMT", value: fxState.controlBinding(\.distAmount), publisher: fxState.$distAmount.eraseToAnyPublisher(), diameter: 14, defaultValue: 0.3).midiLearnParameter(.fxDistAmount)
                ObservedKnob(title: "SHAPE", value: fxState.controlBinding(\.distShape), publisher: fxState.$distShape.eraseToAnyPublisher(), diameter: 14, defaultValue: 0.5).midiLearnParameter(.fxDistShape)
            }
            .padding(.bottom, 2)
        }
        .background(
            LinearGradient(
                colors: [Color(red: 0.28, green: 0.26, blue: 0.24), Color(red: 0.18, green: 0.17, blue: 0.15)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }
    
    // MARK: - Compressor Section View
    private var compSectionView: some View {
        VStack(spacing: 2) {
            HStack(spacing: 3) {
                Button {
                    fxState.compOn.toggle()
                } label: {
                    HStack(spacing: 2) {
                        RetroLED(isOn: fxState.compOn, color: .green, diameter: 4)
                        Text("COMP")
                            .font(.system(size: 7, weight: .black, design: .monospaced))
                            .foregroundColor(fxState.compOn ? Color(red: 0.2, green: 0.7, blue: 0.4) : Color(white: 0.4))
                    }
                }
                .buttonStyle(.plain)
                
                Spacer()
                
                LiveMiniMeter(meter:vuMeter,enabled:fxState.compOn,scale:0.85)
            }
            .padding(.horizontal, 4)
            .padding(.top, 2)
            
            // Level Reduction Meter (6 horizontal LEDs)
            LiveCompressorLEDs(meter:vuMeter,enabled:fxState.compOn)
                .padding(.vertical,2)

            HStack(spacing: 6) {
                ObservedKnob(title: "RATIO", value: fxState.controlBinding(\.compRatio), publisher: fxState.$compRatio.eraseToAnyPublisher(), diameter: 14, defaultValue: 0.5).midiLearnParameter(.fxCompRatio)
                ObservedKnob(title: "THRES", value: fxState.controlBinding(\.compThres), publisher: fxState.$compThres.eraseToAnyPublisher(), diameter: 14, defaultValue: 0.5).midiLearnParameter(.fxCompThres)
            }
            .padding(.bottom, 2)
        }
        .background(
            LinearGradient(
                colors: [Color(red: 0.22, green: 0.30, blue: 0.26), Color(red: 0.15, green: 0.22, blue: 0.18)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }
    
}
private struct LiveMasterMeter: View {
    let meter: VUMeterState
    var body: some View {
        NativeLiveMeter(meter:meter,kind:.master).frame(width:16,height:63)
    }
}
private struct LiveMiniMeter: View {
    let meter: VUMeterState
    let enabled:Bool,scale:Float
    var body: some View {
        NativeLiveMeter(meter:meter,kind:.mini,enabled:enabled,scale:scale).frame(width:14,height:7)
    }
}
private struct LiveCompressorLEDs: View {
    let meter: VUMeterState
    let enabled:Bool
    var body: some View {
        NativeLiveMeter(meter:meter,kind:.compressor,enabled:enabled).frame(width:37,height:4.5)
    }
}
