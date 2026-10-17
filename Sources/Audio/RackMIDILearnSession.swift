import Combine
import RedbirdCore

/// Presentation changes only on user actions or a completed assignment, never on every MIDI packet.
@MainActor final class RackMIDILearnSession: ObservableObject {
    @Published private(set) var isActive = false
    @Published private(set) var selected: ParameterID?
    @Published private(set) var status = "⌘A: MIDI-Learn"
    @Published var mode: MIDIEncoderMode = .absolute
    var onSelect: ((ParameterID, MIDIEncoderMode) -> Bool)?
    var onCancel: (() -> Void)?

    func toggle() {
        if isActive { cancel() }
        else { isActive = true; status = "Markierten Regler anklicken · Esc beendet" }
    }
    func select(_ id: ParameterID) {
        guard isActive, id.isContinuousControl else { return }
        selected = nil
        onCancel?()
        guard onSelect?(id, mode) == true else {
            selected = nil; status = "MIDI in Einstellungen aktivieren und Eingang verbinden"
            return
        }
        selected = id
        status = "\(MIDIParameterChoice.title(id.controlAddress!)) · Hardware-Regler bewegen"
    }
    func completed(address: UInt32, channel: Int, controller: UInt8) {
        guard isActive, selected?.controlAddress == address else { return }
        selected = nil
        status = "Zugeordnet: Ch \(channel) / CC \(controller) · Nächsten Regler wählen"
    }
    func cancel() {
        isActive = false; selected = nil; status = "⌘A: MIDI-Learn"
        onCancel?()
    }
}
