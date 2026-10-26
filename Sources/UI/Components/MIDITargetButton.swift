import SwiftUI

/// Four instances share a single target value: radio semantics, no independent toggles.
@MainActor struct MIDITargetButton: View {
    let unit: Int
    var large = false
    @ObservedObject private var store = SettingsStore.shared
    @Environment(\.computerKeyboardAvailable) private var computerKeyboard
    private var title: String { ["Acid Bass 1", "Acid Bass 2", "Drum 1", "Drum 2"][unit] }
    private var selected: Bool { (store.profile.midi.enabled || computerKeyboard) && store.profile.midi.noteTarget == unit }
    var body: some View {
        Button { store.selectMIDITarget(unit,allowComputerKeyboard:computerKeyboard) } label: {
            HStack(spacing: 2) {
                Circle().fill(selected ? Color.cyan : Color(white: 0.45)).frame(width: large ? 6 : 4, height: large ? 6 : 4)
                Text("MIDI").font(.system(size: large ? 9 : 6, weight: .bold, design: .monospaced))
            }
            .frame(width: large ? 52 : 30, height: large ? 25 : 13)
            .foregroundStyle(selected ? Color.white : Color(white: 0.8))
            .background(RoundedRectangle(cornerRadius: 2).fill(selected ? Color(red: 0.1, green: 0.35, blue: 0.2) : Color(white: 0.2)))
            .overlay(RoundedRectangle(cornerRadius: 2).stroke(selected ? Color.green : Color(white: 0.4), lineWidth: 0.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!store.profile.midi.enabled && !computerKeyboard)
        .accessibilityLabel("MIDI-Ziel \(title)")
        .accessibilityValue(selected ? "ausgewählt" : "nicht ausgewählt")
        .help((store.profile.midi.enabled || computerKeyboard) ? "Controller auf \(title) umschalten" : "MIDI-Eingang in den Einstellungen aktivieren")
    }
}
