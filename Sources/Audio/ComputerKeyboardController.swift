import AppKit
import Combine
import RedbirdCore

/// UI-side key ownership. Existing mailbox/live-note scheduling owns audio work.
@MainActor final class ComputerKeyboardController {
    private let router: MIDIControllerRouter
    private let store: SettingsStore
    private var held: [UInt16:UInt8] = [:]
    private var subscription: AnyCancellable?
    init(router: MIDIControllerRouter, store: SettingsStore) {
        self.router=router;self.store=store
        var target=store.profile.midi.noteTarget, octaves=store.profile.computerKeyboardOctaves
        router.onReset = { [weak self] in self?.held.removeAll() }
        subscription=store.$profile.filter(\.isValid).sink { [weak self] next in
            if next.midi.noteTarget != target || (target<2 && next.computerKeyboardOctaves[target] != octaves[target]) {
                self?.releaseAll()
            }
            target=next.midi.noteTarget;octaves=next.computerKeyboardOctaves
        }
    }
    var heldKeyCount: Int { held.count }
    func keyDown(code: UInt16, characters: String?, modifiers: NSEvent.ModifierFlags = [], isRepeat: Bool = false, isEditingText: Bool = false) -> Bool {
        guard !isEditingText, modifiers.intersection([.command,.option,.control]).isEmpty else {
            releaseAll();return false
        }
        if held[code] != nil { return true }
        guard !isRepeat, let characters else { return false }
        let target=store.profile.midi.noteTarget
        if target<2, let delta=ComputerKeyboardLayout.octaveShift(for:characters) {
            changeOctave(unit:target,delta:delta);return true
        }
        let pitch=target<2 ? ComputerKeyboardLayout.note(for:characters,octave:store.profile.computerKeyboardOctaves[target]) : ComputerKeyboardLayout.drumInstrument(for:characters)
        guard let pitch else { return false }
        let alreadyHeld=held.values.contains(UInt8(pitch))
        held[code]=UInt8(pitch)
        if !alreadyHeld { router.receiveComputerNote(UInt8(pitch),pressed:true) }
        return true
    }
    func keyUp(code: UInt16) -> Bool {
        guard let pitch=held.removeValue(forKey:code) else { return false }
        if !held.values.contains(pitch) { router.receiveComputerNote(pitch,pressed:false) }
        return true
    }
    func changeOctave(unit: Int, delta: Int) {
        guard (0..<2).contains(unit) else { return }
        let current=store.profile.computerKeyboardOctaves[unit]
        store.profile.computerKeyboardOctaves[unit]=min(8,max(1,current+delta))
    }
    func releaseAll() { guard !held.isEmpty else { return };held.removeAll();router.releaseComputerNotes() }
}
