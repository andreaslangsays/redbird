import SwiftUI
import Combine
import RedbirdCore

protocol RackMixState: ObservableObject {
    var volume: Float { get set }
    var pan: Float { get set }
    var delaySend: Float { get set }
    var isMixOn: Bool { get set }
    var distOn: Bool { get set }
    var pcfOn: Bool { get set }
    var compOn: Bool { get set }
    var rackVolumePublisher: AnyPublisher<Float, Never> { get }
    var rackPanPublisher: AnyPublisher<Float, Never> { get }
    var rackDelayPublisher: AnyPublisher<Float, Never> { get }
}
extension TB303State: RackMixState {
    var rackVolumePublisher: AnyPublisher<Float, Never> { $volume.eraseToAnyPublisher() }
    var rackPanPublisher: AnyPublisher<Float, Never> { $pan.eraseToAnyPublisher() }
    var rackDelayPublisher: AnyPublisher<Float, Never> { $delaySend.eraseToAnyPublisher() }
}
extension TR808State: RackMixState {
    var rackVolumePublisher: AnyPublisher<Float, Never> { $volume.eraseToAnyPublisher() }
    var rackPanPublisher: AnyPublisher<Float, Never> { $pan.eraseToAnyPublisher() }
    var rackDelayPublisher: AnyPublisher<Float, Never> { $delaySend.eraseToAnyPublisher() }
}
extension TR909State: RackMixState {
    var rackVolumePublisher: AnyPublisher<Float, Never> { $volume.eraseToAnyPublisher() }
    var rackPanPublisher: AnyPublisher<Float, Never> { $pan.eraseToAnyPublisher() }
    var rackDelayPublisher: AnyPublisher<Float, Never> { $delaySend.eraseToAnyPublisher() }
}

@MainActor private struct RackMIDISwitch: View {
    let unit: Int
    var dark = false
    @ObservedObject private var settings = SettingsStore.shared
    @Environment(\.computerKeyboardAvailable) private var computerKeyboard
    private var selected: Bool { (settings.profile.midi.enabled || computerKeyboard) && settings.profile.midi.noteTarget == unit }
    var body: some View {
        Button { settings.selectMIDITarget(unit,allowComputerKeyboard:computerKeyboard) } label: {
            VStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 3).fill(Color(white: 0.06)).frame(width: 22, height: 22)
                    .overlay(RoundedRectangle(cornerRadius: 1).fill(selected ? RackDesign.cyan : Color(white: 0.24)).padding(5))
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.white.opacity(0.25)))
                Text("MIDI").font(.system(size: 8)).foregroundStyle(dark ? Color(white: 0.85) : Color.black)
            }
        }.buttonStyle(.plain).disabled(!settings.profile.midi.enabled && !computerKeyboard)
            .accessibilityLabel("MIDI-Ziel \(["Synth 1", "Synth 2", "Drum 1", "Drum 2"][unit])")
            .accessibilityValue(selected ? "ausgewählt" : "nicht ausgewählt")
    }
}

@MainActor struct RackMixToggle: View {
    let isOn: Bool
    let onToggle: () -> Void
    var dark: Bool = false
    var compact: Bool = false
    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 4) {
                Circle()
                    .fill(isOn ? Color(red: 0.18, green: 0.96, blue: 0.45) : (dark ? Color(white: 0.22) : Color(white: 0.45)))
                    .frame(width: compact ? 5 : 6, height: compact ? 5 : 6)
                    .shadow(color: isOn ? Color(red: 0.18, green: 0.96, blue: 0.45).opacity(0.85) : .clear, radius: 2.5)
                Text("MIX")
                    .font(.system(size: compact ? 8.5 : 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(isOn ? (dark ? RackDesign.cyan : Color.black) : Color.gray)
            }
            .frame(width: compact ? 38 : 42, height: 20)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Instrument im Mix")
        .accessibilityValue(isOn ? "aktiv" : "stummgeschaltet")
    }
}

@MainActor private final class GlobalFXPowerObserver: ObservableObject {
    @Published var distOn: Bool
    @Published var pcfOn: Bool
    @Published var compOn: Bool
    @Published var delayOn: Bool
    private var cancellables = Set<AnyCancellable>()
    init(_ fxState: MasterFXState?) {
        distOn = fxState?.distOn ?? true
        pcfOn = fxState?.pcfOn ?? true
        compOn = fxState?.compOn ?? true
        delayOn = fxState?.delayOn ?? true
        guard let fxState else { return }
        fxState.$distOn.removeDuplicates().sink { [weak self] v in if self?.distOn != v { self?.distOn = v } }.store(in: &cancellables)
        fxState.$pcfOn.removeDuplicates().sink { [weak self] v in if self?.pcfOn != v { self?.pcfOn = v } }.store(in: &cancellables)
        fxState.$compOn.removeDuplicates().sink { [weak self] v in if self?.compOn != v { self?.compOn = v } }.store(in: &cancellables)
        fxState.$delayOn.removeDuplicates().sink { [weak self] v in if self?.delayOn != v { self?.delayOn = v } }.store(in: &cancellables)
    }
}

@MainActor struct RackMixerStrip<State: RackMixState>: View {
    @ObservedObject var state: State
    @ObservedObject var solo: RackSoloState
    @StateObject private var globalPower: GlobalFXPowerObserver
    let unit: Int
    var compact = false
    init(state: State, solo: RackSoloState, unit: Int, compact: Bool = false, fxState: MasterFXState? = nil) {
        self.state = state
        self.solo = solo
        self.unit = unit
        self.compact = compact
        _globalPower = StateObject(wrappedValue: GlobalFXPowerObserver(fxState))
    }
    private var ids: [ParameterID] { [[.s1Volume, .s1Pan, .s1DelaySend], [.s2Volume, .s2Pan, .s2DelaySend], [.d8Volume, .d8Pan, .d8DelaySend], [.d9Volume, .d9Pan, .d9DelaySend]][unit] }
    var body: some View {
        Group {
            if compact { verticalMixer } else { horizontalMixer }
        }.frame(width: compact ? (unit == 2 ? 106 : 90) : 260)
            .frame(height: compact ? RackDesignLayout.drumBodyHeight : RackDesignLayout.synthHeight, alignment: .top)
            .foregroundStyle(compact ? Color(white: 0.85) : Color.black)
            .background {
                if compact { LinearGradient(colors: [Color(white: 0.23), Color(white: 0.12)], startPoint: .top, endPoint: .bottom) }
                else { RackDesign.metal }
            }
            .overlay(alignment: .leading) { Rectangle().fill(Color.black.opacity(0.5)).frame(width: 1) }
    }
    private var horizontalMixer: some View {
        HStack(alignment: .center, spacing: 15) {
            VStack(spacing: 4) {
                RackMixToggle(isOn: state.isMixOn, onToggle: { state.isMixOn.toggle() }, dark: false, compact: false)
                soloButton
                RackMIDISwitch(unit: unit)
                if unit<2 { ComputerKeyboardOctaveControls(unit:unit) }
            }
            panKnob(32, dark: false)
            delayKnob(32, dark: false)
            RackFader("VOL", value: state.controlBinding(\.volume), publisher: state.rackVolumePublisher, height: 54, showMixerGain:true).midiLearnParameter(ids[0])
            VStack(spacing: 3) { routingButtons }
        }.padding(.horizontal, 12).frame(height: RackDesignLayout.synthHeight)
    }
    private var verticalMixer: some View {
        VStack(spacing: 3) {
            HStack(spacing: 10) {
                RackMixToggle(isOn: state.isMixOn, onToggle: { state.isMixOn.toggle() }, dark: true, compact: true)
                RackMIDISwitch(unit: unit, dark: true)
            }
            soloButton
            HStack(spacing: 10) {
                VStack(spacing: 5) { panKnob(21, dark: true); delayKnob(21, dark: true) }
                RackFader("VOL", value: state.controlBinding(\.volume), publisher: state.rackVolumePublisher, height: 52, showMixerGain:true).midiLearnParameter(ids[0])
            }
            HStack(spacing: 3) {
                fxButton("DIST", enabled: state.distOn, globalOn: globalPower.distOn, height: 18) { state.distOn.toggle() }
                fxButton("PCF", enabled: state.pcfOn, globalOn: globalPower.pcfOn, height: 18) { state.pcfOn.toggle() }
            }
            fxButton("COMP", enabled: state.compOn, globalOn: globalPower.compOn, height: 18) { state.compOn.toggle() }
        }.padding(4).frame(height: RackDesignLayout.drumBodyHeight, alignment: .top)
    }
    private var soloButton: some View {
        Button("SOLO") { solo.toggle(unit: unit) }
            .buttonStyle(RackButtonStyle(selected: solo.isSolo(unit: unit), tint: RackDesign.amber, compact: true, height: 19))
            .accessibilityLabel("\(["Synth 1", "Synth 2", "Drum 1", "Drum 2"][unit]) solo")
            .accessibilityValue(solo.isSolo(unit: unit) ? "an" : "aus")
            .help("Nur Solo-Devices hören; mehrere Solos sind gleichzeitig möglich")
    }
    private func panKnob(_ size: CGFloat, dark: Bool) -> some View {
        RackKnob("PAN", value: state.controlBinding(\.pan), publisher: state.rackPanPublisher, diameter: size, dark: dark).midiLearnParameter(ids[1])
    }
    private func delayKnob(_ size: CGFloat, dark: Bool) -> some View {
        RackKnob("DLY", value: state.controlBinding(\.delaySend), publisher: state.rackDelayPublisher, diameter: size, tint: globalPower.delayOn ? RackDesign.cyan : Color(white: 0.45), dark: dark, defaultValue: 0)
            .opacity(globalPower.delayOn ? 1.0 : 0.55)
            .help(globalPower.delayOn ? "Delay-Send" : "Delay-Send (Global DELAY ist AUS)")
            .midiLearnParameter(ids[2])
    }
    private func fxButton(_ title: String, enabled: Bool, globalOn: Bool, height: CGFloat, action: @escaping () -> Void) -> some View {
        let helpText: String
        if enabled && globalOn { helpText = "\(title): aktiv im Signalweg" }
        else if enabled { helpText = "\(title): im Kanal aktiviert, aber Global \(title) ist AUS (Master-Effekte)" }
        else { helpText = "\(title): aus (Bypass)" }
        return Button(title, action: action)
            .buttonStyle(RackButtonStyle(selected: enabled, tint: globalOn ? RackDesign.orange : Color(white: 0.48), compact: true, height: height))
            .help(helpText)
    }
    @ViewBuilder private var routingButtons: some View {
        fxButton("DIST", enabled: state.distOn, globalOn: globalPower.distOn, height: 21) { state.distOn.toggle() }
        fxButton("PCF", enabled: state.pcfOn, globalOn: globalPower.pcfOn, height: 21) { state.pcfOn.toggle() }
        fxButton("COMP", enabled: state.compOn, globalOn: globalPower.compOn, height: 21) { state.compOn.toggle() }
    }
}

struct RackMenuLabel: View {
    let title: String
    var body: some View {
        HStack(spacing: 4) { Text(title).lineLimit(1); Spacer(minLength: 0); Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(.gray) }
            .font(.system(size: 11.5)).foregroundStyle(Color(white: 0.86)).padding(.horizontal, 8).frame(height: 23)
            .background(LinearGradient(colors: [Color(white: 0.23), Color(white: 0.1)], startPoint: .top, endPoint: .bottom))
            .clipShape(RoundedRectangle(cornerRadius: 3)).overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.black))
    }
}

@MainActor struct RackPatternRail: View {
    let title: String
    @Binding var bank: Int
    @Binding var pattern: Int
    @Binding var length: Int
    let editorTitle: String
    let editorActive: Bool
    let toggleEditor: () -> Void
    let randomize: () -> Void
    let clear: () -> Void
    let copy: () -> Void
    let paste: () -> Void
    let load: () -> Void
    let save: () -> Void
    var compact = false
    var condensed = false
    var body: some View {
        VStack(alignment: .leading, spacing: condensed || compact ? 2 : 5) {
            HStack(spacing: 4) {
                Text(title).font(.system(size: compact ? 10 : 12, weight: .semibold))
                if condensed {
                    Spacer(minLength: 0)
                    Button(action: toggleEditor) { Image(systemName: "pianokeys").font(.system(size: 11)) }.buttonStyle(.plain).accessibilityLabel("\(title) Piano Roll")
                    actions.frame(width: 18)
                }
            }
            VStack(spacing: 3) {
                ForEach(0..<2, id: \.self) { row in
                    HStack(spacing: 3) {
                        ForEach(0..<4, id: \.self) { col in
                            let index = row * 4 + col
                            Button { pattern = index } label: { Text("\(index + 1)").frame(maxWidth: .infinity) }
                                .buttonStyle(RackButtonStyle(selected: pattern == index, compact: true, height: condensed || compact ? 20 : 23))
                                .accessibilityLabel("\(title) Pattern \(index + 1)")
                        }
                    }
                }
            }
            Text("BANK:").font(.system(size: 9.5)).foregroundStyle(Color(white: 0.7))
            HStack(spacing: 3) {
                ForEach(0..<4, id: \.self) { index in
                    Button { bank = index } label: { Text(["A", "B", "C", "D"][index]).frame(maxWidth: .infinity) }.buttonStyle(RackButtonStyle(selected: bank == index, compact: true, height: condensed || compact ? 20 : 23))
                        .accessibilityLabel("\(title) Bank \(["A", "B", "C", "D"][index])")
                }
            }
            if !condensed {
                RackPopupMenu("\(length) Steps", width: compact ? 96 : 140, items: (1...64).map { count in RackPopupItem("\(count) Steps") { length = count } }).accessibilityLabel("\(title) Patternlänge")
                HStack(spacing: 5) {
                    Button(action: toggleEditor) {
                        HStack(spacing: 3) {
                            Image(systemName: "circle.grid.2x2").font(.system(size: 8))
                            Text(editorTitle)
                        }
                    }
                    .buttonStyle(RackButtonStyle(selected: editorActive, compact: true, height: 23))
                    .accessibilityLabel("\(title) \(editorTitle)")
                    actions.frame(width: 24)
                }
                Spacer(minLength: 0)
            }
        }.padding(compact ? 6 : 8).frame(width: compact ? 112 : RackDesignLayout.patternRailWidth)
            .foregroundStyle(Color(white: 0.83)).background(LinearGradient(colors: [Color(red: 0.19, green: 0.22, blue: 0.23), RackDesign.graphite], startPoint: .top, endPoint: .bottom))
    }
    private var actions: some View {
        Menu {
            Button("Zufallspattern", action: randomize); Button("Leeren", action: clear)
            Divider(); Button("Kopieren", action: copy); Button("Einfügen", action: paste)
            Divider(); Button("Pattern laden …", action: load); Button("Pattern sichern …", action: save)
        } label: { Image(systemName: "ellipsis").foregroundStyle(Color(white: 0.8)).frame(height: 25) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).accessibilityLabel("\(title) Patternaktionen")
    }
}
