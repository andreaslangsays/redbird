import SwiftUI
import AppKit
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
            
            SongModeControl(state: engine.songState)

            // BPM Potentiometer Control
            HStack(spacing: 6) {
                RackPotentiometer(
                    value: clock.bpmPotentiometerBinding,
                    defaultValue: SequencerClock.defaultNormalizedBPM,
                    diameter: 22,
                    tint: RackDesign.amber,
                    tooltip: { _ in "\(String(format: "%.1f", clock.bpm)) BPM" },
                    accessibilityLabel: "Tempo",
                    accessibilityValue: "\(String(format: "%.1f", clock.bpm)) BPM"
                ) { direction in
                    let step = NSEvent.modifierFlags.contains(.shift) ? 0.1 : 1.0
                    clock.bpm = max(20.0, min(240.0, clock.bpm + Double(direction) * step))
                }
                RackTempoInput(engine: engine, bpm: $clock.bpm).frame(width: 52)
                Text("BPM").foregroundStyle(.gray).fixedSize()
            }
            .font(.system(size: 13, weight: .medium, design: .monospaced))
            .padding(.horizontal, 8)
            .frame(height: 29)
            .background(Color.black.opacity(0.45))
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .midiLearnParameter(.tempo)
            .help("Tempo / BPM: Potentiometer drehen · Umschalt: Feinabstimmung · Doppelklick: 120 BPM · Klicken zum Eintippen")
            
            // Shuffle Potentiometer Control
            HStack(spacing: 6) {
                Text("Shuffle").foregroundStyle(.gray)
                RackPotentiometer(
                    value: clock.shufflePotentiometerBinding,
                    defaultValue: 0.0,
                    diameter: 22,
                    tint: RackDesign.amber,
                    tooltip: { _ in "\(Int((clock.shuffle * 100).rounded())) %" },
                    accessibilityLabel: "Shuffle",
                    accessibilityValue: "\(Int((clock.shuffle * 100).rounded())) Prozent"
                ) { direction in
                    let step: Float = NSEvent.modifierFlags.contains(.shift) ? 0.005 : 0.01
                    clock.shuffle = max(0.0, min(1.0, clock.shuffle + Float(direction) * step))
                }
                TextField("Shuffle", value: Binding(get: { Int((clock.shuffle * 100).rounded()) }, set: { clock.shuffle = Float(max(0, min(100, $0))) / 100 }), format: .number)
                    .textFieldStyle(.plain)
                    .frame(width: 26)
                    .multilineTextAlignment(.trailing)
                    .accessibilityLabel("Shuffle in Prozent")
                Text("%")
            }
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .padding(.horizontal, 8)
            .frame(height: 29)
            .background(Color.black.opacity(0.45))
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .midiLearnParameter(.shuffle)
            .help("Shuffle / Swing: Potentiometer drehen · Umschalt: Feinabstimmung · Doppelklick: 0 % · Klicken zum Eintippen")
            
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
    @Environment(\.computerKeyboardAvailable) private var computerKeyboard
    var body: some View {
        HStack(spacing: 7) {
            Circle().fill(settings.profile.midi.enabled && manager.connectedSourceName != nil ? Color.green : Color.gray).frame(width: 7, height: 7)
            Text(settings.profile.midi.enabled ? manager.connectedSourceName ?? (computerKeyboard ? "Tastatur aktiv" : "Kein MIDI-Gerät") : (computerKeyboard ? "Tastatur aktiv" : "MIDI aus")).lineLimit(1)
            Text(computerKeyboard && (!settings.profile.midi.enabled || manager.connectedSourceName == nil) ? ["Synth 1","Synth 2","Drum 1","Drum 2"][settings.profile.midi.noteTarget] : settings.profile.midiChannel == 0 ? "Alle Kanäle" : "Kanal \(settings.profile.midiChannel)").foregroundStyle(.gray)
        }.font(.system(size: 10, weight: .medium)).frame(maxWidth: 170)
            .padding(.horizontal, 10).frame(height: 27).background(Color.black.opacity(0.3)).clipShape(RoundedRectangle(cornerRadius: 4))
    }
}
