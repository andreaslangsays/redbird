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
            stepAction: { state.toggleStepForSelectedInstrument(step: $0) }, channelTitle: channelTitle, variant: variant,
            audition: { if $0 > 0 { engine.controller.liveNoteOn(unit: 2, note: $0, velocity: 0.8) } }) {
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
    init(engine: AudioEngine, editorTarget: Binding<Int?>) {
        self.engine = engine; _editorTarget = editorTarget
        _presentation = StateObject(wrappedValue: RackPresentationObserver.drums909(engine.tr909State))
    }
    var body: some View {
        let _ = presentation
        RackDrumMachine(state: state, engine: engine, title: "Drum 2", unit: 3, channels: RackDrumCatalog.channels909, playback: engine.playbackIndicators[3], selected: state.controlBinding(\.selectedInstrument),
            stepValues: state.currentPattern.steps[state.selectedInstrument], length: state.currentPattern.stepCount,
            stepAction: { state.handleStepClick(step: $0, commandKey: NSEvent.modifierFlags.contains(.command), optionKey: NSEvent.modifierFlags.contains(.option)) },
            channelTitle: { RackDrumCatalog.channels909[$0].title }, variant: { _ in nil },
            audition: { if $0 > 0 { engine.controller.liveNoteOn(unit: 3, note: $0, velocity: 0.8) } }, flam: state.controlBinding(\.flamButtonActive)) {
                RackPatternRail(title: "PATTERN", bank: state.controlBinding(\.selectedBank), pattern: state.controlBinding(\.selectedPatternInBank), length: Binding(get: { state.currentPattern.stepCount }, set: { state.currentPattern.stepCount = $0 }), editorTitle: "Raster", editorActive: editorTarget == 3,
                    toggleEditor: { editorTarget = editorTarget == 3 ? nil : 3 }, randomize: { PatternOperations.randomizeTR909(pattern: &state.currentPattern) }, clear: { state.clearCurrentPattern() },
                    copy: { PatternClipboard.shared.copy(state.currentPattern) }, paste: { if let pattern = PatternClipboard.shared.copiedTR909 { state.currentPattern = pattern } },
                    load: { engine.openPattern(unit: 3) }, save: { engine.savePattern(unit: 3) }, compact: true)
        }
    }
}

@MainActor private struct RackDrumMachine<State: RackMixState, Rail: View>: View {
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
    let channelTitle: (Int) -> String
    let variant: (Int) -> Binding<Bool>?
    let audition: (Int) -> Void
    var flam: Binding<Bool>?
    @ViewBuilder let rail: () -> Rail
    private var dark: Bool { unit == 2 }
    @State private var stepPage = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title).font(.system(size: 22, weight: .heavy, design: .rounded))
                    .foregroundStyle(dark ? RackDesign.orange : Color(white: 0.2))
                RackPopupMenu(engine.builtinModID(unit: unit).flatMap(BuiltinModCatalog.preset)?.name ?? "Werkssamples", width:135, items:[RackPopupItem("Werkssamples"){engine.openBuiltinMod(nil,unit:unit)}] + BuiltinModCatalog.presets.map { preset in RackPopupItem(preset.name,id:preset.id){engine.openBuiltinMod(preset,unit:unit)} }).accessibilityLabel("\(title) Klangset")
                Spacer()
                Text("RHYTHM COMPOSER").font(.system(size: 8, weight: .bold, design: .monospaced)).foregroundStyle(dark ? Color(white: 0.6) : Color(white: 0.35))
            }.padding(.horizontal, 16).frame(height: 32)
            HStack(alignment: .top, spacing: 0) {
                rail().frame(height: 226)
                VStack(spacing: 3) {
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(channels) { channel in
                            VStack(spacing: 3) {
                                Button(channelTitle(channel.id)) { selected = channel.id; audition(channel.id) }
                                    .font(.system(size: 9, weight: .heavy, design: .monospaced))
                                    .foregroundStyle(selected == channel.id ? RackDesign.orange : dark ? Color(white: 0.85) : Color(white: 0.15))
                                    .buttonStyle(.plain).frame(height: 20)
                                    .accessibilityLabel("\(title) \(channelTitle(channel.id)) auswählen und vorhören")
                                ForEach(channel.controls) { control in
                                    RackDescriptorKnob(state: state, control: control, dark: dark)
                                }
                                if let binding = variant(channel.id) {
                                    Button { binding.wrappedValue.toggle() } label: {
                                        Text(binding.wrappedValue ? "ALT" : "STD").font(.system(size: 7, weight: .bold))
                                            .padding(3).background(binding.wrappedValue ? RackDesign.orange : Color.gray.opacity(0.3)).foregroundStyle(Color.black)
                                    }.buttonStyle(.plain).accessibilityLabel("\(title) \(channel.title) Variante")
                                }
                            }.frame(maxWidth: .infinity).frame(height: 150, alignment: .top)
                                .background(selected == channel.id ? RackDesign.orange.opacity(0.08) : Color.clear)
                        }
                    }
                    if let flam {
                        HStack {
                            Button("FLAM") { flam.wrappedValue.toggle() }.buttonStyle(RackButtonStyle(selected: flam.wrappedValue, compact: true))
                            Text("⌘ Hit · ⌥ Accent · ⌘⌥ Flam").font(.system(size: 8)).foregroundStyle(Color(white: 0.3))
                            Spacer()
                        }.frame(height: 20)
                    } else {
                        HStack { Text("\(channelTitle(selected)) · STEP SEQUENCER").font(.system(size: 8, weight: .bold, design: .monospaced)).foregroundStyle(Color(white: 0.7)); Spacer() }.frame(height: 20)
                    }
                    CompactStepPagePicker(page: $stepPage)
                    stepKeys
                }.padding(.horizontal, 6)
                RackMixerStrip(state: state, unit: unit, compact: true).frame(height: 226)
            }
        }
        .background {
            if dark { LinearGradient(colors: [Color(red: 0.24, green: 0.21, blue: 0.18), Color(white: 0.1)], startPoint: .top, endPoint: .bottom) }
            else { LinearGradient(colors: [Color(red: 0.84, green: 0.83, blue: 0.77), Color(red: 0.73, green: 0.72, blue: 0.66)], startPoint: .top, endPoint: .bottom) }
        }.frame(height: RackDesignLayout.drumHeight).overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.black))
    }
    private var stepKeys: some View {
        HStack(spacing: 3) {
            ForEach(0..<16, id: \.self) { local in
                let index = stepPage * 16 + local
                VStack(spacing: 3) {
                    PlaybackLED(playback: playback, step: index, color: .yellow, diameter: 3)
                    Button { stepAction(index) } label: {
                        Text(stepValues[index] == 3 ? "F" : "\(index + 1)").font(.system(size: 7, weight: .medium))
                            .foregroundStyle(Color.black.opacity(0.8)).frame(maxWidth: .infinity).frame(height: 26)
                            .background(LinearGradient(colors:[stepColor(index).opacity(0.8),stepColor(index)],startPoint:.top,endPoint:.bottom))
                            .clipShape(RoundedRectangle(cornerRadius: 2))
                            .overlay(RoundedRectangle(cornerRadius: 2).stroke(stepValues[index] > 0 ? RackDesign.orange : Color.black, lineWidth: 1))
                            .overlay(alignment:.top){RoundedRectangle(cornerRadius:1).fill(Color.black.opacity(0.6)).frame(width:5,height:2).padding(.top,3)}
                    }.buttonStyle(.plain).disabled(index >= length)
                        .overlay(NativePressSurface(action: { if index < length { stepAction(index) } }, onPressedChanged: { _ in }))
                        .accessibilityLabel("\(title) \(channelTitle(selected)) Step \(index + 1)")
                        .accessibilityValue(stepValues[index] == 0 ? "aus" : stepValues[index] == 3 ? "Flam" : stepValues[index] == 2 ? "Accent" : "an")
                }
            }
        }.padding(.bottom, 5)
    }
    private func stepColor(_ index: Int) -> Color {
        guard index < length else { return Color(white: 0.3) }
        if !dark {
            switch stepValues[index] {
            case 1: return RackDesign.orange
            case 2: return Color(red: 1, green: 0.85, blue: 0.2)
            case 3: return Color(red: 0.75, green: 0.55, blue: 0.95)
            default: return Color(red: 0.72, green: 0.71, blue: 0.65)
            }
        }
        return [Color(red: 0.85, green: 0.19, blue: 0.12), RackDesign.orange, Color(red: 0.95, green: 0.77, blue: 0.15), Color(white: 0.8)][index % 16 / 4]
    }
}
