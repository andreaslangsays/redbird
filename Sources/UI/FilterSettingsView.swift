import SwiftUI
import RedbirdCore

@MainActor struct FilterSettingsView: View {
    @ObservedObject var store: SettingsStore
    var audioUnit: RackAudioUnit? = nil

    var peakBinding: Binding<Float> { parameterBinding(.peakProtection, fallback: $store.profile.peakProtection) }
    func slopeBinding(_ i: Int) -> Binding<Int> {
        Binding(get: { Int(audioUnit?.parameterValue(ParameterID.filterSlopeIDs[i]) ?? Float(store.profile.synthFilterSlopes[i])) }, set: { value in
            if let audioUnit { audioUnit.setParameter(ParameterID.filterSlopeIDs[i], value: Float(value)) }
            else { store.profile.synthFilterSlopes[i] = value }
        })
    }
    func resonanceBinding(_ i: Int) -> Binding<Float> { parameterBinding(ParameterID.resonanceScaleIDs[i], fallback: $store.profile.synthResonanceScales[i]) }
    private func parameterBinding(_ id: ParameterID, fallback: Binding<Float>) -> Binding<Float> {
        guard let audioUnit else { return fallback }
        return Binding(get: { audioUnit.parameterValue(id) }, set: { audioUnit.setParameter(id, value: $0) })
    }

    var body: some View {
        Group {
            if audioUnit != nil {
                // Refresh host automation only while this preferences page is visible.
                TimelineView(.periodic(from: .now, by: 0.1)) { _ in content }
            } else { content }
        }
    }
    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Klang & Filter").font(.title2.bold())
                Text("Resonanz- und Spitzenschutz").font(.headline)
                Text("Fängt kurze Pegelspitzen vor der Master-Sättigung ab. Die Filterbewegung und die Q-/AMT-Regler bleiben erhalten.")
                    .foregroundStyle(.secondary)
                HStack {
                    Text("Stärke").frame(width: 120, alignment: .leading)
                    VStack(spacing: 2) {
                        Slider(value: peakBinding, in: 0...1, step: 0.01)
                            .accessibilityLabel("Stärke des Spitzenschutzes")
                        HStack { Text("Aus"); Spacer(); Text("Mittel"); Spacer(); Text("Stark") }
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text(percent(peakBinding.wrappedValue)).monospacedDigit().frame(width: 55, alignment: .trailing)
                }
                Divider()
                Text("Filtercharakter pro Synth-Engine").font(.headline)
                Text("Gilt für beide Synth-Spuren, auch bei einem Engine-Wechsel im Pattern. OpenRB verwendet einen festen Zweipol-Tiefpass. Bei den anderen Engines ist die Flankensteilheit wählbar. Die Resonanzintensität verändert die Wirkung des RESO-Reglers.")
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    Text("Engine").frame(width: 120, alignment: .leading)
                    Text("Flankensteilheit").frame(width: 170)
                    Text("Resonanzintensität").frame(maxWidth: .infinity)
                }.font(.caption).foregroundStyle(.secondary)
                ForEach(Array(SynthEngineKind.allCases.enumerated()), id: \.offset) { i, kind in
                    HStack(spacing: 12) {
                        Text(kind.title).frame(width: 120, alignment: .leading)
                        if kind == .tb303 {
                            Text("12 dB/Okt.").foregroundStyle(.secondary).frame(width: 170)
                        } else {
                            Picker("\(kind.title) Flankensteilheit", selection: slopeBinding(i)) {
                                Text("12 dB/Okt.").tag(12)
                                Text("24 dB/Okt.").tag(24)
                            }.pickerStyle(.segmented).labelsHidden().frame(width: 170)
                        }
                        Slider(value: resonanceBinding(i), in: 0...1.5, step: 0.01)
                            .accessibilityLabel("\(kind.title) Resonanzintensität")
                        Text(percent(resonanceBinding(i).wrappedValue)).monospacedDigit().frame(width: 55, alignment: .trailing)
                    }
                }
                Text("Änderungen sind sofort hörbar und werden dauerhaft gespeichert. Songs und Presets behalten ihre Reglerwerte.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Standardklang wiederherstellen") {
                    let defaults = SettingsProfile()
                    peakBinding.wrappedValue = defaults.peakProtection
                    for i in 0..<6 {
                        if i != SynthEngineKind.tb303.rawValue { slopeBinding(i).wrappedValue = defaults.synthFilterSlopes[i] }
                        resonanceBinding(i).wrappedValue = defaults.synthResonanceScales[i]
                    }
                }
            }.padding(24)
        }
    }
    private func percent(_ value: Float) -> String { "\(Int((value * 100).rounded())) %" }
}
