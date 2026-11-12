import SwiftUI
import RedbirdCore

@MainActor struct SettingsView: View {
    @ObservedObject var store: SettingsStore
    var audioUnit: RackAudioUnit? = nil
    private let units = ["Acid Bass · 1", "Acid Bass · 2", "Drum 1", "Drum 2"]
    private let controls = ["Tune", "Cutoff", "Resonance", "Env Mod", "Decay", "Accent"]
    @State private var page = Page.audio

    private enum Page: String, CaseIterable, Identifiable {
        case audio = "Audio"
        case levels = "Pegel"
        case bass = "Acid Bass"
        case synth = "Synth-Engines"
        case filters = "Klang & Filter"
        case midi = "MIDI"

        var id: Self { self }
        var icon: String {
            switch self {
            case .audio: return "speaker.wave.2"
            case .levels: return "slider.horizontal.3"
            case .bass: return "dial.low"
            case .synth: return "waveform.path"
            case .filters: return "line.3.horizontal.decrease"
            case .midi: return "pianokeys"
            }
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                Text("EINSTELLUNGEN")
                    .font(.system(.caption, design: .monospaced).weight(.bold))
                    .tracking(1.4)
                    .foregroundStyle(RackDesign.amber)
                    .padding(.bottom, 10)
                ForEach(Page.allCases) { item in
                    Button { page = item } label: {
                        Label(item.rawValue, systemImage: item.icon)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(RackButtonStyle(selected: page == item, height: 30))
                    .accessibilityAddTraits(page == item ? .isSelected : [])
                }
                Spacer(minLength: 0)
            }
            .padding(18).frame(width: 180).background(RackDesign.darkChassisDeep)
            Rectangle().fill(Color.black).frame(width: 1)
            content.frame(maxWidth: 850, maxHeight: .infinity, alignment: .topLeading)
            Spacer(minLength: 0)
        }
        .modifier(RackPanelSurface())
        .buttonStyle(RackButtonStyle())
        .tint(RackDesign.orange)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .audio:
            ScrollView {
                if audioUnit == nil {
                    AudioOutputSettingsView()
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Audio-Ausgang").font(.title2.bold())
                        Text("Das Ausgangsgerät wird in den Audio-Einstellungen der DAW gewählt.")
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(24)
                }
            }
        case .levels: levels
        case .bass: bass
        case .synth: SynthEngineSettingsView(store: store, audioUnit: audioUnit)
        case .filters: FilterSettingsView(store: store, audioUnit: audioUnit)
        case .midi: MIDISettingsView(store: store, manager: .shared, showsComputerKeyboard: audioUnit == nil)
        }
    }

    private var levels: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Instrumente ausbalancieren").font(.title2.bold())
                Text("Dauerhafter Pegelabgleich zusätzlich zu den Lautstärkereglern im Rack. Änderungen sind sofort hörbar.").foregroundStyle(.secondary)
                ForEach(0..<4) { i in
                    HStack {
                        Text(units[i]).frame(width: 110, alignment: .leading)
                        Slider(value: $store.profile.unitTrims[i], in: -12...12, step: 0.5)
                            .accessibilityLabel("\(units[i]) Pegelabgleich")
                        Text(String(format: "%+.1f dB", store.profile.unitTrims[i])).monospacedDigit().frame(width: 75, alignment: .trailing)
                    }
                }
                Divider().padding(.vertical, 4)
                Text("Synth-Engines ausbalancieren").font(.headline)
                Text("Individuelle Lautstärke pro Synth-Engine (-12 dB bis +12 dB), wirksam auf beiden Synth-Spuren.").font(.caption).foregroundStyle(.secondary)
                ForEach(SynthEngineKind.allCases) { kind in
                    let i = kind.rawValue
                    HStack {
                        Text(kind.title).frame(width: 110, alignment: .leading)
                        Slider(value: $store.profile.engineTrims[i], in: -12...12, step: 0.5)
                            .accessibilityLabel("\(kind.title) Engine-Pegel")
                        Text(String(format: "%+.1f dB", store.profile.engineTrims[i])).monospacedDigit().frame(width: 75, alignment: .trailing)
                    }
                }
                Text("Die Drum 1 startet mit +3 dB. Der Ausgangsschutz bleibt aktiv; bei hoher Summe begrenzt er den Gesamtpegel.").font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Alle neutral (0 dB)") {
                        store.profile.unitTrims = [0, 0, 0, 0]
                        store.profile.engineTrims = Array(repeating: 0, count: 6)
                    }
                    Button("Standardabgleich") {
                        store.profile.unitTrims = SettingsProfile().unitTrims
                        store.profile.engineTrims = SettingsProfile().engineTrims
                    }
                }
            }.padding(24)
        }
    }

    private var bass: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("303-Bedienbereiche").font(.title2.bold())
                Text("Grenzen für beide Acid Bass. Angaben in Prozent des normierten Reglerwegs; die bestehenden Klangkennlinien bleiben erhalten. Aktuelle Werte werden auf den Bereich begrenzt.").foregroundStyle(.secondary)
                ForEach(0..<6) { i in
                    HStack {
                        Text(controls[i]).frame(width: 85, alignment: .leading)
                        Text("Min.")
                        Slider(value: rangeBinding(i, minimum: true), in: 0...0.99, step: 0.01)
                            .accessibilityLabel("\(controls[i]) Minimum")
                        Text(percent(store.profile.bassRanges[i].minimum)).monospacedDigit().frame(width: 40)
                        Text("Max.")
                        Slider(value: rangeBinding(i, minimum: false), in: 0.01...1, step: 0.01)
                            .accessibilityLabel("\(controls[i]) Maximum")
                        Text(percent(store.profile.bassRanges[i].maximum)).monospacedDigit().frame(width: 40)
                    }
                }
                Button("Volle Reglerbereiche") { store.profile.bassRanges = SettingsProfile().bassRanges }
            }.padding(24)
        }
    }

    private func percent(_ value: Float) -> String { "\(Int((value * 100).rounded())) %" }
    private func rangeBinding(_ i: Int, minimum: Bool) -> Binding<Float> {
        Binding(get: { minimum ? store.profile.bassRanges[i].minimum : store.profile.bassRanges[i].maximum }, set: { value in
            let value = (value * 100).rounded() / 100
            var range = store.profile.bassRanges[i]
            if minimum { range.minimum = min(value, range.maximum - 0.01) }
            else { range.maximum = max(value, range.minimum + 0.01) }
            store.profile.bassRanges[i] = range
        })
    }
}
