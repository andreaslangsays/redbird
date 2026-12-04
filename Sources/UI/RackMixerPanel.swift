import SwiftUI
import Combine
import RedbirdCore

/// Shared by the standalone rack and AUv3. Continuous values are observed only by controls.
@MainActor struct RackMixerPanel: View {
    static let collapsedHeight: CGFloat = 30
    static let expandedHeight: CGFloat = 330

    let engine: AudioEngine
    @AppStorage("rackMixerExpanded") private var expanded = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Button { expanded.toggle() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        Text("Mixer")
                    }.font(.system(size: 13, weight: .bold, design: .monospaced))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Mixer")
                .accessibilityValue(expanded ? "aufgeklappt" : "eingeklappt")
                MixerCompatibilityStatus(state: engine.mixerState)
                Spacer(minLength: 8)
                Button("Alle Stumm aufheben") { engine.clearMixerMutes() }
                    .buttonStyle(RackButtonStyle(compact: true, height: 22))
                Button("Alle Solo aufheben") { engine.soloState.reset() }
                    .buttonStyle(RackButtonStyle(compact: true, height: 22))
            }.padding(.horizontal, 24).frame(height: Self.collapsedHeight)
            if expanded {
                let globalPower = mixerFlags(engine.fxState.$delayOn, engine.fxState.$distOn,
                                             engine.fxState.$pcfOn, engine.fxState.$compOn)
                let initialGlobal = MixerFlags(mix: engine.fxState.delayOn, dist: engine.fxState.distOn,
                                               pcf: engine.fxState.pcfOn, comp: engine.fxState.compOn)
                HStack(alignment: .top, spacing: 10) {
                    MixerChannel(state: engine.synth1State, engine: engine, unit: 0,
                                 flags: mixerFlags(engine.synth1State),
                                 globalFlags: globalPower, initialGlobal: initialGlobal)
                    MixerChannel(state: engine.synth2State, engine: engine, unit: 1,
                                 flags: mixerFlags(engine.synth2State),
                                 globalFlags: globalPower, initialGlobal: initialGlobal)
                    MixerChannel(state: engine.tr808State, engine: engine, unit: 2,
                                 flags: mixerFlags(engine.tr808State),
                                 globalFlags: globalPower, initialGlobal: initialGlobal)
                    MixerChannel(state: engine.tr909State, engine: engine, unit: 3,
                                 flags: mixerFlags(engine.tr909State),
                                 globalFlags: globalPower, initialGlobal: initialGlobal)
                    MixerMaster(state: engine.fxState, meter: engine.vuMeter)
                        .frame(width: 190)
                }.padding(.horizontal, 24).padding(.bottom, 10)
            }
        }
        .foregroundStyle(Color(white: 0.86))
        .frame(width: RackDesignLayout.width)
        .transaction { $0.animation = nil }
        .modifier(RackPanelSurface())
    }
}

@MainActor private struct MixerCompatibilityStatus: View {
    let state: MixerState
    @State private var usesChannelMix: Bool

    init(state: MixerState) {
        self.state = state
        _usesChannelMix = State(initialValue: state.configuration != nil)
    }

    var body: some View {
        Text(usesChannelMix ? "Kanal-Mischung" : "Bisheriger Effektpfad – Mix-Regler aktiviert Kanal-Mischung")
            .font(.system(size: 10)).foregroundStyle(usesChannelMix ? Color.gray : RackDesign.amber)
            .lineLimit(1)
            .onReceive(state.$configuration.map { $0 != nil }.removeDuplicates()) { value in
                if usesChannelMix != value { usesChannelMix = value }
            }
    }
}

private struct MixerFlags: Equatable {
    let mix: Bool
    let dist: Bool
    let pcf: Bool
    let comp: Bool
}

private func mixerFlags<A: Publisher, B: Publisher, C: Publisher, D: Publisher>(
    _ mix: A, _ dist: B, _ pcf: C, _ comp: D
) -> AnyPublisher<MixerFlags, Never>
where A.Output == Bool, B.Output == Bool, C.Output == Bool, D.Output == Bool,
      A.Failure == Never, B.Failure == Never, C.Failure == Never, D.Failure == Never {
    mix.combineLatest(dist, pcf, comp)
        .map { MixerFlags(mix: $0, dist: $1, pcf: $2, comp: $3) }
        .removeDuplicates().eraseToAnyPublisher()
}

private func mixerFlags(_ state: TB303State) -> AnyPublisher<MixerFlags, Never> {
    mixerFlags(state.$isMixOn, state.$distOn, state.$pcfOn, state.$compOn)
}
private func mixerFlags(_ state: TR808State) -> AnyPublisher<MixerFlags, Never> {
    mixerFlags(state.$isMixOn, state.$distOn, state.$pcfOn, state.$compOn)
}
private func mixerFlags(_ state: TR909State) -> AnyPublisher<MixerFlags, Never> {
    mixerFlags(state.$isMixOn, state.$distOn, state.$pcfOn, state.$compOn)
}

@MainActor private struct MixerChannel<State: RackMixState>: View {
    let state: State
    let engine: AudioEngine
    let unit: Int
    let flags: AnyPublisher<MixerFlags, Never>
    let globalFlags: AnyPublisher<MixerFlags, Never>
    let initialGlobal: MixerFlags

    private var title: String { ["Synth 1", "Synth 2", "Drum 1", "Drum 2"][unit] }
    private var ids: [ParameterID] {
        [[.s1Volume, .s1Pan, .s1DelaySend], [.s2Volume, .s2Pan, .s2DelaySend],
         [.d8Volume, .d8Pan, .d8DelaySend], [.d9Volume, .d9Pan, .d9DelaySend]][unit]
    }

    var body: some View {
        VStack(spacing: 8) {
            Text(title).font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundStyle(RackDesign.amber)
            HStack(alignment: .top, spacing: 16) {
                RackFader("VOL", value: state.controlBinding(\.volume), publisher: state.rackVolumePublisher,
                          height: 104, showMixerGain: true)
                    .midiLearnParameter(ids[0])
                    .accessibilityLabel("\(title) Lautstärke")
                VStack(spacing: 10) {
                    RackKnob("PAN", value: state.controlBinding(\.pan), publisher: state.rackPanPublisher,
                             diameter: 32, dark: true, formatter: Self.panText,
                             accessibilityTitle: "\(title) Panorama")
                        .midiLearnParameter(ids[1])
                    HStack(spacing: 5) {
                        MixerMuteButton(state: state, title: title, publisher: flags)
                        MixerSoloButton(solo: engine.soloState, unit: unit, title: title)
                    }
                }
            }
            Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1)
            HStack(alignment: .top, spacing: 8) {
                MixerDelayControl(value: state.controlBinding(\.delaySend),
                                  publisher: state.rackDelayPublisher, parameter: ids[2],
                                  channel: title, globalFlags: globalFlags, initialGlobal: initialGlobal.mix)
                MixerEffectControl(engine: engine, unit: unit, effect: .pcf, channel: title,
                                   channelFlags: flags, globalFlags: globalFlags,
                                   initialChannel: state.pcfOn, initialGlobal: initialGlobal.pcf)
                MixerEffectControl(engine: engine, unit: unit, effect: .distortion, channel: title,
                                   channelFlags: flags, globalFlags: globalFlags,
                                   initialChannel: state.distOn, initialGlobal: initialGlobal.dist)
                MixerEffectControl(engine: engine, unit: unit, effect: .compressor, channel: title,
                                   channelFlags: flags, globalFlags: globalFlags,
                                   initialChannel: state.compOn, initialGlobal: initialGlobal.comp)
            }
            MixerBypassButtons(state: state, title: title, publisher: flags,
                               globalFlags: globalFlags, initialGlobal: initialGlobal)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity).frame(height: 290)
        .background(RackDesign.darkChassisDeep)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.white.opacity(0.1)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    private static func panText(_ value: Float) -> String {
        let offset = Int(((value - 0.5) * 200).rounded())
        if offset == 0 { return "Mitte" }
        return "\(abs(offset)) % \(offset < 0 ? "L" : "R")"
    }
}

@MainActor private struct MixerAmountControl: View {
    let title: String
    let value: Binding<Float>
    let publisher: AnyPublisher<Float, Never>
    let parameter: ParameterID
    let accessibilityTitle: String
    var defaultValue: Float = 1
    var isActive: Bool = true

    var body: some View {
        VStack(spacing: 3) {
            RackKnob(title, value: value, publisher: publisher, diameter: 32,
                     tint: isActive ? RackDesign.cyan : Color(white: 0.45), dark: true,
                     defaultValue: defaultValue, accessibilityTitle: accessibilityTitle)
                .midiLearnParameter(parameter)
            MixerPercentReadout(initial: value.wrappedValue, publisher: publisher, isActive: isActive)
        }
        .opacity(isActive ? 1.0 : 0.45)
        .frame(maxWidth: .infinity)
    }
}

@MainActor private struct MixerDelayControl: View {
    let value: Binding<Float>
    let publisher: AnyPublisher<Float, Never>
    let parameter: ParameterID
    let channel: String
    let globalFlags: AnyPublisher<MixerFlags, Never>
    @State private var globalOn: Bool

    init(value: Binding<Float>, publisher: AnyPublisher<Float, Never>, parameter: ParameterID,
         channel: String, globalFlags: AnyPublisher<MixerFlags, Never>, initialGlobal: Bool) {
        self.value = value; self.publisher = publisher; self.parameter = parameter
        self.channel = channel; self.globalFlags = globalFlags
        _globalOn = State(initialValue: initialGlobal)
    }

    var body: some View {
        MixerAmountControl(title: "DELAY", value: value, publisher: publisher, parameter: parameter,
                           accessibilityTitle: "\(channel) Delay-Send", defaultValue: 0, isActive: globalOn)
            .help(globalOn ? "\(channel) Delay-Send" : "\(channel) Delay-Send (Global DELAY ist AUS)")
            .onReceive(globalFlags.map(\.mix).removeDuplicates()) { if globalOn != $0 { globalOn = $0 } }
    }
}

@MainActor private struct MixerEffectControl: View {
    let engine: AudioEngine
    let unit: Int
    let effect: MixerEffect
    let channel: String
    let channelFlags: AnyPublisher<MixerFlags, Never>
    let globalFlags: AnyPublisher<MixerFlags, Never>
    @State private var channelOn: Bool
    @State private var globalOn: Bool

    init(engine: AudioEngine, unit: Int, effect: MixerEffect, channel: String,
         channelFlags: AnyPublisher<MixerFlags, Never>, globalFlags: AnyPublisher<MixerFlags, Never>,
         initialChannel: Bool, initialGlobal: Bool) {
        self.engine = engine; self.unit = unit; self.effect = effect; self.channel = channel
        self.channelFlags = channelFlags; self.globalFlags = globalFlags
        _channelOn = State(initialValue: initialChannel)
        _globalOn = State(initialValue: initialGlobal)
    }

    private var isActive: Bool { channelOn && globalOn }
    private var helpText: String {
        if !channelOn { return "\(channel) \(effect.title)-Mix (im Kanal ausgeschaltet · unten unter KANAL-EFFEKTE aktivieren)" }
        if !globalOn { return "\(channel) \(effect.title)-Mix (im Kanal aktiv, aber Global \(effect.title) ist AUS)" }
        return "\(channel) \(effect.title)-Mix (aktiv im Signalweg)"
    }

    var body: some View {
        MixerAmountControl(title: effect.title,
                           value: Binding(get: { engine.mixerMix(unit: unit, effect: effect) },
                                          set: { engine.setMixerMix(unit: unit, effect: effect, value: $0) }),
                           publisher: engine.mixerMixPublisher(unit: unit, effect: effect),
                           parameter: ParameterID.mixerMixID(unit: unit, effect: effect),
                           accessibilityTitle: "\(channel) \(effect.title)-Mix",
                           isActive: isActive)
            .help(helpText)
            .onReceive(channelFlags.map { Self.flag($0, for: effect) }.removeDuplicates()) {
                if channelOn != $0 { channelOn = $0 }
            }
            .onReceive(globalFlags.map { Self.flag($0, for: effect) }.removeDuplicates()) {
                if globalOn != $0 { globalOn = $0 }
            }
    }

    private static func flag(_ flags: MixerFlags, for effect: MixerEffect) -> Bool {
        switch effect {
        case .distortion: return flags.dist
        case .pcf: return flags.pcf
        case .compressor: return flags.comp
        }
    }
}

@MainActor private struct MixerPercentReadout: View {
    @StateObject private var observer: ParameterValueObserver
    let isActive: Bool
    init(initial: Float, publisher: AnyPublisher<Float, Never>, isActive: Bool = true) {
        self.isActive = isActive
        _observer = StateObject(wrappedValue: ParameterValueObserver(initial: initial, publisher: publisher))
    }
    var body: some View {
        Text("\(Int((observer.value * 100).rounded())) %")
            .font(.system(size: 10, design: .monospaced))
            .foregroundStyle(isActive ? RackDesign.amber : Color.gray).monospacedDigit()
            .accessibilityHidden(true)
    }
}

@MainActor private struct MixerMuteButton<State: RackMixState>: View {
    let state: State
    let title: String
    let publisher: AnyPublisher<MixerFlags, Never>
    @State private var muted: Bool

    init(state: State, title: String, publisher: AnyPublisher<MixerFlags, Never>) {
        self.state = state; self.title = title; self.publisher = publisher
        _muted = SwiftUI.State(initialValue: !state.isMixOn)
    }
    var body: some View {
        Button("MUTE") { state.isMixOn.toggle() }
            .buttonStyle(RackButtonStyle(selected: muted, tint: RackDesign.red, compact: true, height: 24))
            .accessibilityLabel("\(title) stumm")
            .accessibilityValue(muted ? "an" : "aus")
            .onReceive(publisher.map { !$0.mix }.removeDuplicates()) { if muted != $0 { muted = $0 } }
    }
}

@MainActor private struct MixerSoloButton: View {
    @ObservedObject var solo: RackSoloState
    let unit: Int
    let title: String
    var body: some View {
        Button("SOLO") { solo.toggle(unit: unit) }
            .buttonStyle(RackButtonStyle(selected: solo.isSolo(unit: unit), tint: RackDesign.amber,
                                        compact: true, height: 24))
            .accessibilityLabel("\(title) solo")
            .accessibilityValue(solo.isSolo(unit: unit) ? "an" : "aus")
            .help("Mehrere Solos sind gleichzeitig möglich; gespeicherte Mutes bleiben erhalten")
    }
}

@MainActor private struct MixerBypassButtons<State: RackMixState>: View {
    let state: State
    let title: String
    let publisher: AnyPublisher<MixerFlags, Never>
    let globalFlags: AnyPublisher<MixerFlags, Never>
    @State private var flags: MixerFlags
    @State private var global: MixerFlags

    init(state: State, title: String, publisher: AnyPublisher<MixerFlags, Never>,
         globalFlags: AnyPublisher<MixerFlags, Never>, initialGlobal: MixerFlags) {
        self.state = state; self.title = title; self.publisher = publisher; self.globalFlags = globalFlags
        _flags = SwiftUI.State(initialValue: MixerFlags(mix: state.isMixOn, dist: state.distOn,
                                                pcf: state.pcfOn, comp: state.compOn))
        _global = SwiftUI.State(initialValue: initialGlobal)
    }
    var body: some View {
        VStack(spacing: 5) {
            Text("KANAL-EFFEKTE").font(.system(size: 8, weight: .medium, design: .monospaced))
                .foregroundStyle(Color.gray)
            HStack(spacing: 5) {
                effectButton("DIST", enabled: flags.dist, globalOn: global.dist) { state.distOn.toggle() }
                effectButton("PCF", enabled: flags.pcf, globalOn: global.pcf) { state.pcfOn.toggle() }
                effectButton("COMP", enabled: flags.comp, globalOn: global.comp) { state.compOn.toggle() }
            }
        }
        .onReceive(publisher) { if flags != $0 { flags = $0 } }
        .onReceive(globalFlags) { if global != $0 { global = $0 } }
    }
    private func effectButton(_ effect: String, enabled: Bool, globalOn: Bool, action: @escaping () -> Void) -> some View {
        let effective = enabled && globalOn
        let helpText: String
        if effective { helpText = "\(effect): aktiv im Signalweg · Mix-Wert bleibt erhalten" }
        else if enabled { helpText = "\(effect): im Kanal aktiviert, aber Global \(effect) ist AUS" }
        else { helpText = "\(effect): aus (Bypass) · Mix-Wert bleibt erhalten" }
        return Button(effect, action: action)
            .buttonStyle(RackButtonStyle(selected: enabled, tint: globalOn ? RackDesign.orange : Color(white: 0.48), compact: true, height: 23))
            .accessibilityLabel("\(title) \(effect) Kanal-Effekt")
            .accessibilityValue(effective ? "aktiv" : (enabled ? "global aus" : "Bypass"))
            .help(helpText)
    }
}

@MainActor private struct MixerMaster: View {
    let state: MasterFXState
    let meter: VUMeterState
    @State private var masterCompOn: Bool
    @State private var globalCompOn: Bool

    init(state: MasterFXState, meter: VUMeterState) {
        self.state = state
        self.meter = meter
        _masterCompOn = State(initialValue: state.masterCompOn)
        _globalCompOn = State(initialValue: state.compOn)
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("MASTER").font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundStyle(RackDesign.amber)
                Spacer()
                Button("COMP") { state.masterCompOn.toggle() }
                    .buttonStyle(RackButtonStyle(selected: masterCompOn,
                                                tint: globalCompOn ? RackDesign.orange : Color(white: 0.48),
                                                compact: true, height: 20))
                    .help(masterCompOn && !globalCompOn
                          ? "Master-Kompressor aktiviert, aber Global COMP ist AUS"
                          : "Kompressor auf Master-Summe schalten")
                    .accessibilityLabel("Master Kompressor")
                    .accessibilityValue(masterCompOn ? (globalCompOn ? "an" : "global aus") : "aus")
            }.padding(.horizontal, 10)
            HStack(alignment: .top, spacing: 20) {
                VStack(spacing: 4) {
                    NativeLiveMeter(meter: meter, kind: .rackMaster).frame(width: 82, height: 112)
                        .accessibilityLabel("Master Stereo-Pegel")
                    HStack { Text("L"); Spacer(); Text("R") }.frame(width: 78)
                        .font(.system(size: 9, design: .monospaced))
                }
                RackFader("VOL", value: state.controlBinding(\.masterVolume),
                          publisher: state.$masterVolume.eraseToAnyPublisher(), height: 104, showMixerGain: true)
                    .midiLearnParameter(.fxMasterVolume)
                    .accessibilityLabel("Master Lautstärke")
            }
            MixerGlobalPowerStatus(state: state)
            Spacer(minLength: 0)
        }.padding(.vertical, 8).frame(maxWidth: .infinity).frame(height: 290)
            .background(RackDesign.graphite).clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.white.opacity(0.1)))
            .onReceive(state.$masterCompOn.removeDuplicates()) { if masterCompOn != $0 { masterCompOn = $0 } }
            .onReceive(state.$compOn.removeDuplicates()) { if globalCompOn != $0 { globalCompOn = $0 } }
    }
}

@MainActor private struct MixerGlobalPowerStatus: View {
    let state: MasterFXState
    @State private var flags: MixerFlags
    init(state: MasterFXState) {
        self.state = state
        _flags = SwiftUI.State(initialValue: MixerFlags(mix: state.delayOn, dist: state.distOn,
                                                pcf: state.pcfOn, comp: state.compOn))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("GLOBAL POWER").font(.system(size: 9, weight: .bold, design: .monospaced))
            status("DELAY", enabled: flags.mix) { state.delayOn.toggle() }
            status("PCF", enabled: flags.pcf) { state.pcfOn.toggle() }
            status("DIST", enabled: flags.dist) { state.distOn.toggle() }
            status("COMP", enabled: flags.comp) { state.compOn.toggle() }
        }
        .onReceive(mixerFlags(state.$delayOn, state.$distOn, state.$pcfOn, state.$compOn)) {
            if flags != $0 { flags = $0 }
        }
    }
    private func status(_ title: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Circle().fill(enabled ? RackDesign.amber : Color.gray.opacity(0.35)).frame(width: 5, height: 5)
                Text(title).font(.system(size: 9, design: .monospaced))
                Spacer(minLength: 10)
                Text(enabled ? "AN" : "AUS").font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(enabled ? RackDesign.amber : Color.gray)
            }.frame(width: 120)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) global")
        .accessibilityValue(enabled ? "an" : "aus")
        .help("Global \(title) ein-/ausschalten")
    }
}
