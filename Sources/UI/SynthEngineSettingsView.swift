import SwiftUI
import RedbirdCore

@MainActor struct SynthEngineSettingsView: View {
    @ObservedObject var store: SettingsStore
    var audioUnit: RackAudioUnit?
    @State private var kind = SynthEngineKind.tb303

    var body: some View {
        Group {
            if audioUnit != nil {
                TimelineView(.periodic(from: .now, by: 0.1)) { _ in content }
            } else {
                content
            }
        }
    }

    private var content: some View {
        let index = kind.rawValue
        let order = binding(ParameterID.filterOrderIDs[index], fallback: Binding(
            get: { store.profile.synthCharacters[index].filterAfterVCA ? 1 : 0 },
            set: { store.profile.synthCharacters[index].filterAfterVCA = $0 >= 0.5 }
        ))
        let skew = binding(ParameterID.waveSkewIDs[index], fallback: $store.profile.synthCharacters[index].waveSkew)
        let drift = binding(ParameterID.analogDriftIDs[index], fallback: $store.profile.synthCharacters[index].analogDrift)
        let rate = kind.lfoRateParameter.map {
            binding($0, fallback: $store.profile.synthCharacters[index].lfoRate)
        }
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Synth-Engines").font(.title2.bold())
                    Spacer()
                    Picker("Engine", selection: $kind) {
                        ForEach(SynthEngineKind.allCases) { engine in Text(engine.title).tag(engine) }
                    }.frame(width: 230)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text(kind.synthesisType).font(.headline)
                    Text(kind.signalPath(filterAfterVCA: order.wrappedValue >= 0.5))
                        .font(.callout.monospaced().weight(.semibold))
                        .foregroundStyle(RackDesign.amber)
                        .textSelection(.enabled)
                    Text(kind.oscillatorDefinition)
                    Text(kind.modulationDefinition).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14).background(RackDesign.darkChassisDeep, in: RoundedRectangle(cornerRadius: 5))
                if kind != .tb303 {
                    VStack(alignment: .leading, spacing: 12) {
                        parameter("Phasenform", value: skew, range: -1...1)
                        parameter("Analogdrift", value: drift, range: 0...1)
                        if let rate {
                            parameter("LFO-Tempo", value: rate, range: 0.25...4)
                                .help("Multiplikator der durch Motion bestimmten LFO-Frequenz")
                        }
                        Text("Die Phasenform verschiebt die Wellenform innerhalb eines Zyklus. Analogdrift variiert Tonhöhe und Form mit geglätteten Zufallswerten. Die Einstellung gilt für beide Synth-Spuren, wenn sie diese Engine verwenden.")
                            .font(.caption).foregroundStyle(.secondary)
                        Picker("Signalreihenfolge", selection: order) {
                            Text("Filter → VCA").tag(Float(0))
                            Text("VCA → Filter").tag(Float(1))
                        }.pickerStyle(.segmented)
                        Button("Standard der Engine") {
                            skew.wrappedValue = 0
                            drift.wrappedValue = 0
                            order.wrappedValue = 0
                            rate?.wrappedValue = 1
                        }
                    }
                }
            }.padding(24)
        }
    }

    private func binding(_ id: ParameterID, fallback: Binding<Float>) -> Binding<Float> {
        guard let audioUnit else { return fallback }
        return Binding(get: { audioUnit.parameterValue(id) }, set: { audioUnit.setParameter(id, value: $0) })
    }

    private func parameter(_ label: String, value: Binding<Float>, range: ClosedRange<Float>) -> some View {
        HStack {
            Text(label).frame(width: 105, alignment: .leading)
            Slider(value: value, in: range, step: 0.01).accessibilityLabel(label)
            Text("\(Int((100 * value.wrappedValue).rounded())) %")
                .font(.callout.monospacedDigit()).frame(width: 62, alignment: .trailing)
        }
    }
}
