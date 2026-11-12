import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor struct AudioExportPanel: View {
    let engine: AudioEngine
    @Environment(\.dismiss) private var dismiss
    @State private var bars = 4
    @State private var tail = 2.0
    @State private var job: Task<Void, Never>?
    @State private var message: String?
    private var isSong: Bool { engine.songState.arrangement.mode == .song }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Audio exportieren").font(.title2.bold())
            Text("Stereo-WAV · 44,1 kHz · 24 Bit").font(.callout.monospaced()).foregroundStyle(RackDesign.amber)
            if isSong {
                Text("Song-Arrangement · \(engine.songState.arrangement.durationBeats.formatted()) Beats")
                Stepper("Ausklang: \(tail.formatted()) s", value: $tail, in: 0...15, step: 0.5)
                    .disabled(job != nil)
            } else {
                Stepper("Aktive Patterns · \(bars) Takte", value: $bars, in: 1...256)
                    .disabled(job != nil)
            }
            if let message { Text(message).foregroundStyle(.red) }
            HStack {
                if job != nil { ProgressView().controlSize(.small); Text("WAV wird gerendert …") }
                Spacer()
                Button("Abbrechen") {
                    if let job { job.cancel() } else { dismiss() }
                }.keyboardShortcut(.cancelAction)
                Button("WAV sichern …", action: export).keyboardShortcut(.defaultAction)
                    .buttonStyle(RackButtonStyle(selected: true))
                    .disabled(job != nil || (isSong && engine.songState.arrangement.durationBeats == 0))
            }
        }
        .padding(28).frame(width: 480)
        .modifier(RackPanelSurface()).buttonStyle(RackButtonStyle()).tint(RackDesign.orange)
        .preferredColorScheme(.dark).interactiveDismissDisabled(job != nil)
        .onDisappear { job?.cancel() }
    }

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.wav]
        panel.nameFieldStringValue = "\(engine.documentTitle).wav"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        message = nil
        job = Task {
            defer { job = nil }
            do {
                try await engine.exportAudio(to: url, patternBars: bars, tailSeconds: tail)
                dismiss()
            } catch is CancellationError {
                dismiss()
            } catch {
                message = error.localizedDescription
            }
        }
    }
}
