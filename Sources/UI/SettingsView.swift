import SwiftUI
import RedbirdCore

@MainActor struct SettingsView: View {
    @ObservedObject var store: SettingsStore
    var audioUnit: RackAudioUnit? = nil
    private let units = ["Acid Bass · 1", "Acid Bass · 2", "Drum 1", "Drum 2"]
    private let controls = ["Tune", "Cutoff", "Resonance", "Env Mod", "Decay", "Accent"]
    var body: some View {
        TabView {
            if audioUnit == nil {
                AudioOutputSettingsView().tabItem { Label("Audio", systemImage: "speaker.wave.2") }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Audio-Ausgang").font(.title2.bold())
                    Text("Die DAW verwaltet den Audio-Ausgang der Audio Unit. Das Ausgangsgerät wählst du in den Audio-Einstellungen deiner DAW.")
                    Spacer()
                }.padding(24).tabItem { Label("Audio", systemImage: "speaker.wave.2") }
            }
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
                    ForEach(Array(SynthEngineKind.allCases.enumerated()), id: \.offset) { i, kind in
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
            }.tabItem { Label("Pegel", systemImage: "slider.horizontal.3") }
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
                Spacer()
            }.padding(24).tabItem { Label("Acid Bass", systemImage: "dial.low") }
            FilterSettingsView(store: store, audioUnit: audioUnit)
                .tabItem { Label("Klang & Filter", systemImage: "waveform.path") }
            MIDISettingsView(store:store,manager:.shared,showsComputerKeyboard:audioUnit == nil)
                .tabItem { Label("MIDI", systemImage: "pianokeys") }
        }.frame(width: 760, height: 590)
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
