import SwiftUI
import RedbirdCore

@MainActor struct RackWorkspaceTransport: View {
    let engine: AudioEngine
    @ObservedObject var clock: SequencerClock
    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 5) {
                Button { engine.rewind() } label: { Image(systemName: "backward.end.fill").frame(width: 28) }.accessibilityLabel("Zurück zum Anfang")
                Button { engine.startPlayback() } label: { Image(systemName: "play.fill").frame(width: 28) }.accessibilityLabel("Wiedergabe starten")
                    .buttonStyle(RackButtonStyle(selected: clock.isPlaying, tint: RackDesign.cyan))
                Button { engine.stopPlayback() } label: { Image(systemName: "stop.fill").frame(width: 28) }.accessibilityLabel("Wiedergabe stoppen")
                RackRecordButton(engine: engine)
            }.buttonStyle(RackButtonStyle())
            HStack(spacing: 6) {
                RackTempoInput(engine: engine, bpm: $clock.bpm).frame(width: 55)
                Text("BPM").foregroundStyle(.gray).fixedSize()
                Stepper("Tempo", value: Binding(get: { clock.bpm }, set: { clock.bpm = max(20, min(240, $0)) }), in: 20...240).labelsHidden()
            }.font(.system(size: 13, weight: .medium, design: .monospaced))
                .padding(.horizontal, 10).frame(height: 29).background(Color.black.opacity(0.45)).clipShape(RoundedRectangle(cornerRadius: 4))
                .midiLearnParameter(.tempo)
            HStack(spacing: 7) {
                Text("Shuffle").foregroundStyle(.gray)
                TextField("Shuffle", value: Binding(get: { Int((clock.shuffle * 100).rounded()) }, set: { clock.shuffle = Float(max(0, min(100, $0))) / 100 }), format: .number)
                    .textFieldStyle(.plain).frame(width: 28).accessibilityLabel("Shuffle in Prozent")
                Text("%")
                Stepper("Shuffle", value: Binding(get: { Int((clock.shuffle * 100).rounded()) }, set: { clock.shuffle = Float(max(0, min(100, $0))) / 100 }), in: 0...100).labelsHidden()
            }.font(.system(size: 11, weight: .medium, design: .monospaced)).midiLearnParameter(.shuffle)
            Text(String(format: "TAKT %03d", clock.songBar)).font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundStyle(Color(white: 0.6))
            Spacer(minLength: 6)
            RackMIDIConnectionStatus()
            Button("Panic") { MIDIManager.shared.panic() }.buttonStyle(RackButtonStyle()).help("Alle gehaltenen MIDI-Noten beenden")
        }.foregroundStyle(Color(white: 0.9))
    }
}

@MainActor private struct RackMIDIConnectionStatus: View {
    @ObservedObject private var manager = MIDIManager.shared
    @ObservedObject private var settings = SettingsStore.shared
    var body: some View {
        HStack(spacing: 7) {
            Circle().fill(settings.profile.midi.enabled && manager.connectedSourceName != nil ? Color.green : Color.gray).frame(width: 7, height: 7)
            Text(settings.profile.midi.enabled ? manager.connectedSourceName ?? "Kein MIDI-Gerät" : "MIDI aus").lineLimit(1)
            Text(settings.profile.midiChannel == 0 ? "Alle Kanäle" : "Kanal \(settings.profile.midiChannel)").foregroundStyle(.gray)
        }.font(.system(size: 10, weight: .medium)).frame(maxWidth: 170)
            .padding(.horizontal, 10).frame(height: 27).background(Color.black.opacity(0.3)).clipShape(RoundedRectangle(cornerRadius: 4))
    }
}
