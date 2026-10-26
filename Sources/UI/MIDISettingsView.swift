import SwiftUI
import RedbirdCore

struct MIDIParameterChoice: Identifiable {
    let id: UInt32
    let title: String
    static let all: [MIDIParameterChoice] = ParameterID.allCases.compactMap { id in
        guard id.isContinuousControl, let address = id.controlAddress else { return nil }
        let name = String(describing: id)
        let group: String, tail: String
        if name.hasPrefix("s1") { group = "Acid Bass 1"; tail = String(name.dropFirst(2)) }
        else if name.hasPrefix("s2") { group = "Acid Bass 2"; tail = String(name.dropFirst(2)) }
        else if name.hasPrefix("d8") { group = "Drum 1"; tail = String(name.dropFirst(2)) }
        else if name.hasPrefix("d9") { group = "Drum 2"; tail = String(name.dropFirst(2)) }
        else if name.hasPrefix("fx") { group = "Effekte"; tail = String(name.dropFirst(2)) }
        else { group = "Transport"; tail = name.capitalized }
        let label = tail.replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
        return .init(id: address, title: "\(group) · \(label)")
    }
    static func title(_ address: UInt32) -> String { all.first { $0.id == address }?.title ?? "Parameter \(address)" }
}

@MainActor struct MIDISettingsView: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var manager: MIDIManager
    var showsComputerKeyboard = true
    @State private var learnTarget: UInt32 = 0x1001
    @State private var learnMode: MIDIEncoderMode = .absolute
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Live-MIDI").font(.title2.bold())
                    Spacer()
                    Button("Panic · Noten aus") { manager.panic() }
                }
                if showsComputerKeyboard {
                    VStack(alignment:.leading,spacing:6) {
                        Text("Computertastatur · Standalone").font(.headline)
                        Text("Immer verfügbar, auch ohne MIDI-Gerät. Die MIDI-Taste im Rack wählt das Spielziel.")
                        Text("Weiß: A S D F G H J K L Ö Ä · Schwarz: W E T Z U O P").font(.system(.caption,design:.monospaced))
                        Text("Y/X: Oktave des gewählten Synths. Drums: elf feste Instrumente auf den weißen Tasten. Akkorde bei polyphonen Engines; 303 mit letzter-Note-Priorität.").font(.caption).foregroundStyle(.secondary)
                        HStack {
                            ForEach(0..<2,id:\.self) { unit in
                                Stepper("Synth \(unit+1): C\(store.profile.computerKeyboardOctaves[unit])",value:$store.profile.computerKeyboardOctaves[unit],in:1...8)
                            }
                        }
                        Text("Texteingaben und Cmd-/Option-/Ctrl-Kürzel bleiben frei.").font(.caption).foregroundStyle(.secondary)
                    }.padding(10).background(Color.secondary.opacity(0.08)).clipShape(RoundedRectangle(cornerRadius:6))
                }
                Toggle(showsComputerKeyboard ? "Hardware-MIDI-Eingang aktiv" : "MIDI-Eingang aktiv", isOn: $store.profile.midi.enabled)
                HStack {
                    Picker("Gerät", selection: sourceBinding) {
                        Text("Automatisch (MiniLab bevorzugt)").tag(Int64.min)
                        ForEach(manager.sources) { source in Text(source.name).tag(Int64(source.id)) }
                        if let selected = store.profile.midi.sourceID, !manager.sources.contains(where: { $0.id == selected }) {
                            Text("Gespeichertes Gerät nicht verbunden").tag(Int64(selected))
                        }
                    }
                    Button("Aktualisieren") { manager.refreshSources() }
                }
                HStack {
                    Picker("Kanal", selection: $store.profile.midiChannel) {
                        Text("Alle").tag(0); ForEach(1...16, id: \.self) { Text("\($0)").tag($0) }
                    }
                    Text("Spielziel: \(["Acid Bass 1", "Acid Bass 2", "Drum 1", "Drum 2"][store.profile.midi.noteTarget])")
                    Text("MIDI-Taste im Rack").font(.caption).foregroundStyle(.secondary)
                }
                Toggle("Regler folgen dem MIDI-Ziel im Rack", isOn: $store.profile.midi.controlsFollowTarget)
                if store.profile.midi.noteTarget >= 2 {
                    HStack {
                        Picker("Drum-Noten", selection: $store.profile.midi.drumLayout) {
                            Text("Pads in Folge").tag(MIDIDrumLayout.pads); Text("General MIDI").tag(MIDIDrumLayout.gm)
                        }
                        if store.profile.midi.drumLayout == .pads {
                            Stepper("Erste Pad-Note: \(store.profile.midi.padBaseNote)", value: $store.profile.midi.padBaseNote, in: 0...117)
                        }
                    }
                    Text("Pads in Folge: BD, SD, LT, MT, HT, RS, CP, \(store.profile.midi.noteTarget == 2 ? "CB, CY, OH, CH" : "CH, OH, Crash, Ride").").font(.caption).foregroundStyle(.secondary)
                }
                patternTriggerSettings
                HStack {
                    Image(systemName: manager.connectedSourceName == nil ? "circle" : "checkmark.circle.fill")
                    Text(manager.connectedSourceName ?? "Kein MIDI-Gerät verbunden")
                    Spacer()
                }.foregroundStyle(.secondary)
                Text(manager.lastMessage).font(.caption.monospaced()).foregroundStyle(.secondary)
                if let error = manager.error { Text(error).foregroundStyle(.red).font(.caption) }
                Divider()
                Text("Regler zuordnen").font(.headline)
                HStack {
                    Picker("Parameter", selection: $learnTarget) {
                        ForEach(learnChoices) { Text($0.title).tag($0.id) }
                    }.labelsHidden().frame(maxWidth: .infinity)
                    Picker("Encoder-Modus", selection: $learnMode) {
                        ForEach(MIDIEncoderMode.allCases) { Text($0.title).tag($0) }
                    }.labelsHidden().frame(width: 175)
                    Button(manager.learningAddress == nil ? "MIDI-Learn" : "Abbrechen") {
                        if manager.learningAddress == nil { manager.beginLearn(address: learnTarget, mode: learnMode) }
                        else { manager.cancelLearn() }
                    }.disabled(manager.learningAddress == nil && (!store.profile.midi.enabled || manager.connectedSourceName == nil))
                }
                if let address = manager.learningAddress {
                    Text("Jetzt einen Controller-Regler für \(MIDIParameterChoice.title(address)) bewegen.").font(.caption).foregroundStyle(.orange)
                } else {
                    Text("Parameter und passenden Encoder-Modus wählen, MIDI-Learn drücken, dann den Hardware-Regler bewegen. Die Zuordnung wird automatisch gespeichert.").font(.caption).foregroundStyle(.secondary)
                }
                LazyVStack(alignment: .leading, spacing: 8) {
                    if store.profile.midi.mappings.isEmpty { Text("Noch keine Regler zugeordnet.").foregroundStyle(.secondary) }
                    ForEach(store.profile.midi.mappings) { mapping in
                        HStack {
                            Text(MIDIParameterChoice.title(mapping.parameterAddress)).frame(maxWidth: .infinity, alignment: .leading)
                                .foregroundStyle(isActive(mapping) ? Color.primary : Color.secondary)
                            Text("Ch \(mapping.channel) · CC \(mapping.controller)").font(.caption.monospaced())
                            Picker("Modus", selection: modeBinding(mapping.parameterAddress)) {
                                ForEach(MIDIEncoderMode.allCases) { Text($0.title).tag($0) }
                            }.labelsHidden().frame(width: 170)
                            Button { store.profile.midi.mappings.removeAll { $0.id == mapping.id } } label: { Image(systemName: "trash") }.accessibilityLabel("\(MIDIParameterChoice.title(mapping.parameterAddress)) Zuordnung entfernen")
                        }
                    }
                }
                Text("303 monophon mit letzter Note und Sustain (CC64). CC120/123: Noten aus. MIDI-Clock, Pitchbend und NRPN folgen später. Für MiniLab-Encoder den Modus im Arturia MIDI Control Center prüfen.").font(.caption).foregroundStyle(.secondary)
            }.padding(24)
        }
        .onAppear { updateLearnTarget() }
        .onChange(of: store.profile.midi.noteTarget) { _ in manager.cancelLearn(); updateLearnTarget() }
        .onChange(of: store.profile.midi.controlsFollowTarget) { _ in manager.cancelLearn(); updateLearnTarget() }
    }
    private var patternTriggerSettings: some View {
        GroupBox("Pattern per MIDI-Pads triggern") {
            VStack(alignment: .leading, spacing: 8) {
                Picker("Ziel", selection: $store.profile.midi.patternTriggerTarget) {
                    ForEach(MIDIPatternTriggerTarget.allCases) { Text($0.title).tag($0) }
                }
                HStack {
                    Picker("Pad-Kanal", selection: $store.profile.midi.patternTriggerChannel) {
                        Text("Wie Hauptkanal").tag(0)
                        ForEach(1...16, id: \.self) { channel in
                            Text(channel == 10 ? "Kanal 10 · MiniLab-Pads" : "Kanal \(channel)").tag(channel)
                        }
                    }
                    Stepper("Erste Pad-Note: \(store.profile.midi.patternTriggerBaseNote)",
                        value: $store.profile.midi.patternTriggerBaseNote, in: 0...116)
                }.disabled(store.profile.midi.patternTriggerTarget == .off)
                Text("Noten \(store.profile.midi.patternTriggerBaseNote)–\(Int(store.profile.midi.patternTriggerBaseNote) + 7): Pattern 1–8 · Noten \(Int(store.profile.midi.patternTriggerBaseNote) + 8)–\(Int(store.profile.midi.patternTriggerBaseNote) + 11): Bank A–D.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Wechsel am jeweiligen Schleifenende. Ein eigener Pad-Kanal lässt die Tastatur weiter normal spielen.")
                    .font(.caption).foregroundStyle(.secondary)
            }.padding(6)
        }
    }
    private var learnChoices: [MIDIParameterChoice] {
        MIDIParameterChoice.all.filter { choice in
            !store.profile.midi.controlsFollowTarget || MIDIConfiguration.parameterUnit(choice.id) == nil || MIDIConfiguration.parameterUnit(choice.id) == store.profile.midi.noteTarget
        }
    }
    private func isActive(_ mapping: MIDIParameterMapping) -> Bool {
        !store.profile.midi.controlsFollowTarget || mapping.instrument == nil || mapping.instrument == store.profile.midi.noteTarget
    }
    private func updateLearnTarget() {
        guard !learnChoices.contains(where: { $0.id == learnTarget }) else { return }
        learnTarget = [0x1001, 0x2001, 0x3005, 0x4000][store.profile.midi.noteTarget]
    }
    private var sourceBinding: Binding<Int64> {
        Binding(get: { store.profile.midi.sourceID.map(Int64.init) ?? Int64.min }, set: { store.profile.midi.sourceID = $0 == Int64.min ? nil : Int32($0) })
    }
    private func modeBinding(_ address: UInt32) -> Binding<MIDIEncoderMode> {
        Binding(get: { store.profile.midi.mappings.first { $0.id == address }?.mode ?? .absolute }, set: { mode in
            if let i = store.profile.midi.mappings.firstIndex(where: { $0.id == address }) { store.profile.midi.mappings[i].mode = mode }
        })
    }
}
