import SwiftUI

/// Observe record arming at the small transport control boundary.
@MainActor struct RackRecordButton: View {
    @ObservedObject var engine: AudioEngine
    var body: some View {
        Button { engine.isRecording.toggle() } label: {
            HStack(spacing: 5) {
                Circle().fill(engine.isRecording ? Color.red : Color(white: 0.45))
                    .frame(width: 8, height: 8)
                    .shadow(color: engine.isRecording ? Color.red.opacity(0.8) : .clear, radius: 3)
                Text("REC").font(.system(size: 11, weight: .bold, design: .monospaced))
            }.frame(minWidth: 50)
        }
        .buttonStyle(RackButtonStyle(selected: engine.isRecording, tint: .red))
        .accessibilityLabel("MIDI-Aufnahme")
        .accessibilityValue(engine.isRecording ? "bereit" : "aus")
        .help("REC aktivieren und Wiedergabe starten, dann MIDI-Noten in das laufende Pattern aufnehmen")
    }
}
