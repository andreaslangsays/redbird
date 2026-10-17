import AppKit
import SwiftUI

/// This field owns its editor so transport keys never alter unrelated text fields.
@MainActor struct RackTempoInput: NSViewRepresentable {
    let engine: AudioEngine
    @Binding var bpm: Double

    func makeNSView(context: Context) -> TempoTextField {
        let field = TempoTextField()
        configure(field)
        return field
    }

    func updateNSView(_ field: TempoTextField, context: Context) {
        configure(field)
        if field.currentEditor() == nil { field.displayTempo() }
    }

    private func configure(_ field: TempoTextField) {
        field.readTempo = { bpm }
        field.writeTempo = { bpm = $0 }
        field.toggleTransport = engine.audioUnitHost == nil ? { TransportShortcut.perform(on: engine) } : nil
        if field.stringValue.isEmpty { field.displayTempo() }
    }
}

@MainActor final class TempoTextField: NSTextField, NSTextFieldDelegate {
    var readTempo: () -> Double = { 120 }
    var writeTempo: (Double) -> Void = { _ in }
    var toggleTransport: (() -> Void)?
    private var dragOrigin: NSPoint?
    private var dragTempo: Double = 120
    private var didDrag = false
    private var cancelling = false

    init() {
        super.init(frame: .zero)
        cell = TempoTextFieldCell(textCell: "")
        isEditable = true
        isSelectable = true
        isBordered = false
        drawsBackground = false
        font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        textColor = NSColor(white: 0.9, alpha: 1)
        focusRingType = .none
        delegate = self
        setAccessibilityLabel("Tempo")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func displayTempo() {
        stringValue = readTempo().formatted(.number.precision(.fractionLength(1)).grouping(.never))
    }

    private func commit() {
        let text = currentEditor()?.string ?? stringValue
        if let value = Double(text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")), value.isFinite {
            writeTempo(max(20, min(240, value)))
        }
        displayTempo()
    }

    func finishEditing(cancel: Bool = false) {
        cancelling = cancel
        if !cancel { commit() }
        // End editing explicitly: the shared SwiftUI focus state is not involved.
        window?.makeFirstResponder(nil)
        displayTempo()
        cancelling = false
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        if !cancelling { commit() }
        displayTempo()
    }

    func handleKey(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty else { return false }
        switch event.keyCode {
        case 49:
            guard let toggleTransport else { return false }
            if !event.isARepeat {
                finishEditing()
                toggleTransport()
            }
            return true
        case 36, 76:
            finishEditing()
            return true
        case 53:
            finishEditing(cancel: true)
            return true
        default: return false
        }
    }

    /// Prepare before the host's menu receives its key equivalent, without consuming it.
    func prepareHostSpace(_ event: NSEvent) -> Bool {
        guard toggleTransport == nil, event.keyCode == 49,
              event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty else { return false }
        if !event.isARepeat { finishEditing() }
        return true
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard currentEditor() != nil else { return super.performKeyEquivalent(with: event) }
        if prepareHostSpace(event) { return false }
        return handleKey(event) || super.performKeyEquivalent(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        // Defer editing until mouse-up to distinguish a click from a vertical drag.
        dragOrigin = event.locationInWindow
        dragTempo = readTempo()
        didDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let origin = dragOrigin else { return }
        let distance = event.locationInWindow.y - origin.y
        guard didDrag || abs(distance) >= 3 else { return }
        if !didDrag { finishEditing(cancel: true) }
        didDrag = true
        writeTempo(max(20, min(240, dragTempo + Double(distance))))
        displayTempo()
    }

    override func mouseUp(with event: NSEvent) {
        guard dragOrigin != nil else { return }
        dragOrigin = nil
        if !didDrag { selectText(nil) }
    }
}

@MainActor private final class TempoTextFieldCell: NSTextFieldCell {
    private let tempoEditor = TempoFieldEditor()

    override func fieldEditor(for controlView: NSView) -> NSTextView? {
        tempoEditor.tempoField = controlView as? TempoTextField
        tempoEditor.isFieldEditor = true
        return tempoEditor
    }
}

@MainActor private final class TempoFieldEditor: NSTextView {
    weak var tempoField: TempoTextField?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if tempoField?.prepareHostSpace(event) == true { return false }
        return tempoField?.handleKey(event) == true || super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if tempoField?.handleKey(event) == true { return }
        if event.keyCode == 49, event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
           let field = tempoField, field.toggleTransport == nil {
            // An AU belongs to its host's transport responder chain.
            field.finishEditing()
            field.nextResponder?.keyDown(with: event)
            return
        }
        super.keyDown(with: event)
    }
}
