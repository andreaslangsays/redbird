import SwiftUI
import AppKit
import RedbirdCore

private struct MIDILearnTarget: ViewModifier {
    let id: ParameterID
    @EnvironmentObject private var learn: RackMIDILearnSession
    func body(content: Content) -> some View {
        content.disabled(learn.isActive).overlay {
            if learn.isActive, id.isContinuousControl {
                Button { learn.select(id) } label: {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.cyan.opacity(learn.selected == id ? 0.3 : 0.1))
                        .overlay(RoundedRectangle(cornerRadius: 3)
                            .stroke(learn.selected == id ? Color.orange : Color.cyan, lineWidth: 2))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .overlay(NativePressSurface(action: { learn.select(id) }, onPressedChanged: { _ in }))
                .accessibilityLabel("MIDI-Learn: \(MIDIParameterChoice.title(id.controlAddress!))")
                .accessibilityValue(learn.selected == id ? "Wartet auf Hardware-Regler" : "Lernziel auswählen")
                .help("Für MIDI-Learn auswählen; der Parameterwert bleibt erhalten")
            }
        }
    }
}
extension View {
    func midiLearnParameter(_ id: ParameterID) -> some View { modifier(MIDILearnTarget(id: id)) }
}

@MainActor struct RackMIDILearnBar: View {
    @EnvironmentObject private var learn: RackMIDILearnSession
    var body: some View {
        HStack(spacing: 8) {
            Button { learn.toggle() } label: {
                Label("LEARN", systemImage: "dial.low.fill")
                    .foregroundStyle(learn.isActive ? Color.black : Color.white)
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(learn.isActive ? Color.cyan : Color(white: 0.25))
                    .clipShape(RoundedRectangle(cornerRadius: 3))
            }.buttonStyle(.plain).help("MIDI-Learn umschalten (⌘A); Escape beendet")
            Text(learn.status).lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(learn.isActive ? Color.cyan : Color(white: 0.7))
                .frame(maxWidth: .infinity, alignment: .leading)
            if learn.isActive {
                Picker("Encoder", selection: $learn.mode) {
                    ForEach(MIDIEncoderMode.allCases) { Text($0.title).tag($0) }
                }.labelsHidden().frame(width: 145)
                    .onChange(of: learn.mode) { _ in if let id = learn.selected { learn.select(id) } }
                Button("Esc") { learn.cancel() }.buttonStyle(.plain).foregroundStyle(Color.white)
            }
        }.font(.system(size: 9, weight: .semibold))
            .padding(.horizontal, 8).frame(height: 30).background(Color(white: 0.09))
    }
}

/// Only the rack's window intercepts the shortcut; text fields retain Select All.
@MainActor struct RackMIDILearnShortcuts: NSViewRepresentable {
    let learn: RackMIDILearnSession
    func makeNSView(context: Context) -> LearnShortcutView {
        let view = LearnShortcutView(); view.learn = learn; return view
    }
    func updateNSView(_ view: LearnShortcutView, context: Context) { view.learn = learn }
    static func dismantleNSView(_ view: LearnShortcutView, coordinator: ()) { view.removeMonitor() }
}
@MainActor final class LearnShortcutView: NSView {
    weak var learn: RackMIDILearnSession?
    private var monitor: Any?
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow(); removeMonitor()
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let window = self.window, let learn = self.learn,
                  event.window === window || (event.window === window.attachedSheet && window.attachedSheet != nil),
                  !(event.window is NSSavePanel) else { return event }
            let consumed = RackMIDILearnShortcut.handle(keyCode: event.keyCode,
                characters: event.charactersIgnoringModifiers, modifiers: event.modifierFlags,
                isRepeat: event.isARepeat, isEditingText: event.window?.firstResponder is NSTextView, learn: learn)
            return consumed ? nil : event
        }
    }
    func removeMonitor() { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }
}

@MainActor enum RackMIDILearnShortcut {
    static func handle(keyCode: UInt16, characters: String?, modifiers: NSEvent.ModifierFlags,
                       isRepeat: Bool, isEditingText: Bool, learn: RackMIDILearnSession) -> Bool {
        let keys = modifiers.intersection([.command, .option, .control, .shift])
        if keyCode == 53, keys.isEmpty, learn.isActive { learn.cancel(); return true }
        if characters?.lowercased() == "a", keys == .command, !isEditingText {
            if !isRepeat { learn.toggle() }
            return true
        }
        return false
    }
}

/// The toolbar keeps Learn available without a permanent instruction row.
@MainActor struct RackMIDILearnToolbarButton: View {
    @EnvironmentObject private var learn: RackMIDILearnSession
    var body: some View {
        Button { learn.toggle() } label: {
            Text("MIDI Learn")
                .foregroundStyle(Color.black)
                .fixedSize()
        }.buttonStyle(RackButtonStyle(selected: true, tint: learn.isActive ? RackDesign.cyan : RackDesign.orange))
            .help("MIDI-Learn (⌘A); Escape beendet")
            .accessibilityLabel("MIDI-Learn")
            .accessibilityValue(learn.isActive ? "aktiv" : "inaktiv")
    }
}

@MainActor struct RackMIDILearnActiveStatus: View {
    @EnvironmentObject private var learn: RackMIDILearnSession
    var body: some View {
        if learn.isActive { RackMIDILearnBar() }
    }
}
