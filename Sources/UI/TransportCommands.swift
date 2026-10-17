import SwiftUI
import AppKit

private struct AudioTransportFocusKey: FocusedValueKey {
    typealias Value = AudioEngine
}
extension FocusedValues {
    var audioTransport: AudioEngine? {
        get { self[AudioTransportFocusKey.self] }
        set { self[AudioTransportFocusKey.self] = newValue }
    }
}

@MainActor enum TransportShortcut {
    static func perform(on engine: AudioEngine?, isAutoRepeat: Bool = false) {
        guard let engine, !isAutoRepeat else { return }
        engine.togglePlayback()
    }
}

/// Scene-scoped native shortcut; it keeps working when a rack control has keyboard focus.
@MainActor struct TransportCommands: Commands {
    @FocusedValue(\.audioTransport) private var audioTransport
    var body: some Commands {
        CommandMenu("Transport") {
            Button("Play / Stop") {
                let event = NSApp.currentEvent
                let repeatKey = event?.type == .keyDown && event?.isARepeat == true
                TransportShortcut.perform(on:audioTransport,isAutoRepeat:repeatKey)
            }
            .keyboardShortcut(.space,modifiers:[])
            .disabled(audioTransport == nil)
        }
    }
}
