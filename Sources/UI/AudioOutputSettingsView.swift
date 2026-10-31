import SwiftUI

@MainActor struct AudioOutputSettingsView: View {
    @ObservedObject private var output = AudioOutputState.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Audio-Ausgang").font(.title2.bold())
            Picker("Ausgangsgerät", selection: Binding(get: { output.selectedUID }, set: { output.select(uid: $0) })) {
                Text("Systemstandard").tag("")
                ForEach(output.devices) { device in Text(device.name).tag(device.uid) }
                if output.unavailable { Text("Gespeichertes Gerät (nicht verbunden)").tag(output.selectedUID) }
            }
            .accessibilityLabel("Audio-Ausgang wählen")
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 10) {
                GridRow { Text("Aktiver Ausgang").foregroundStyle(.secondary); Text(output.currentName) }
                GridRow { Text("Samplerate").foregroundStyle(.secondary); Text(output.sampleRate > 0 ? String(format: "%.1f kHz", output.sampleRate / 1000) : "–") }
                GridRow { Text("Audiopuffer").foregroundStyle(.secondary); Text(output.bufferFrames.map { "\($0) Samples" } ?? "–") }
            }
            if output.unavailable {
                Text("Das gespeicherte Gerät ist nicht verbunden. Die App verwendet den Systemausgang und wechselt bei erneuter Verbindung zurück.").foregroundStyle(.secondary)
            }
            Text("Die Auswahl gilt für Redbird und wird gespeichert. Bei einem Gerätewechsel stoppt die Wiedergabe kurz. Mit Systemstandard folgt die App dem macOS-Ausgang.").font(.callout).foregroundStyle(.secondary)
            if let problem = output.problem { Text(problem).foregroundStyle(.red).textSelection(.enabled) }
            Button("Geräteliste aktualisieren") { output.refresh() }
            Spacer()
        }.padding(24).onAppear { output.refresh() }
    }
}
