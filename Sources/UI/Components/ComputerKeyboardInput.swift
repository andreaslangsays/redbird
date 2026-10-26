import SwiftUI
import AppKit

private struct ComputerKeyboardAvailableKey: EnvironmentKey { static let defaultValue=false }
extension EnvironmentValues {
    var computerKeyboardAvailable: Bool {
        get { self[ComputerKeyboardAvailableKey.self] }
        set { self[ComputerKeyboardAvailableKey.self]=newValue }
    }
}

/// Installed exclusively by the standalone rack. The AUv3 editor never owns an
/// event monitor, so typing/shortcuts in a DAW stay with the host.
@MainActor struct ComputerKeyboardInput: NSViewRepresentable {
    let engine: AudioEngine
    let store: SettingsStore
    let manager: MIDIManager
    func makeNSView(context:Context) -> ComputerKeyboardMonitorView {
        let view=ComputerKeyboardMonitorView()
        view.activateKeyboard = { [weak engine,weak store,weak manager] in
            guard let engine,let store,let manager else { return nil }
            manager.attach(engine:engine,store:store)
            return manager.computerKeyboard
        }
        return view
    }
    func updateNSView(_ view:ComputerKeyboardMonitorView,context:Context) {}
    static func dismantleNSView(_ view:ComputerKeyboardMonitorView,coordinator:()) { view.removeMonitor() }
}

@MainActor final class ComputerKeyboardMonitorView: NSView {
    weak var keyboard: ComputerKeyboardController?
    var activateKeyboard: (() -> ComputerKeyboardController?)?
    private var monitor: Any?
    private var observers: [NSObjectProtocol]=[]
    private var menuDepth=0
    private var installed=false
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow();removeMonitor()
        guard let window else { return }
        installed=true
        if window.isKeyWindow { activate() }
        monitor=NSEvent.addLocalMonitorForEvents(matching:[.keyDown,.keyUp,.flagsChanged,.leftMouseDown,.rightMouseDown]) { [weak self] event in
            self?.handle(event) == true ? nil : event
        }
        observe(NSWindow.didBecomeKeyNotification,object:window) { [weak self] in self?.activate() }
        for name in [NSWindow.didResignKeyNotification,NSWindow.willCloseNotification,NSWindow.willBeginSheetNotification] {
            observe(name,object:window) { [weak self] in self?.keyboard?.releaseAll() }
        }
        observe(NSApplication.willResignActiveNotification) { [weak self] in self?.keyboard?.releaseAll() }
        observe(NSMenu.didBeginTrackingNotification) { [weak self] in
            guard let self else { return };self.menuDepth+=1;self.keyboard?.releaseAll()
        }
        observe(NSMenu.didEndTrackingNotification) { [weak self] in self?.menuDepth=max(0,(self?.menuDepth ?? 0)-1) }
        observe(NSWindow.didUpdateNotification,object:window) { [weak self] in self?.releaseIfEditing() }
    }
    private func observe(_ name:Notification.Name,object:AnyObject?=nil,action:@escaping ()->Void) {
        observers.append(NotificationCenter.default.addObserver(forName:name,object:object,queue:.main) { _ in action() })
    }
    private func activate() { if let activateKeyboard { keyboard=activateKeyboard() } }
    private var editingText: Bool { window?.firstResponder is NSTextView || window?.firstResponder is NSTextField }
    private func releaseIfEditing() { if window?.isKeyWindow == true,editingText { keyboard?.releaseAll() } }
    func handle(_ event:NSEvent) -> Bool {
        guard installed else { return false }
        // Release captured physical keys even after modifiers or first responder change.
        if event.type == .keyUp { return keyboard?.keyUp(code:event.keyCode) ?? false }
        guard let window,window.isKeyWindow,event.window === window,
              window.attachedSheet == nil,NSApp.modalWindow == nil,menuDepth==0 else { return false }
        switch event.type {
        case .keyDown:
            return keyboard?.keyDown(code:event.keyCode,characters:event.charactersIgnoringModifiers,
                modifiers:event.modifierFlags,isRepeat:event.isARepeat,isEditingText:editingText) ?? false
        case .flagsChanged:
            if !event.modifierFlags.intersection([.command,.option,.control]).isEmpty { keyboard?.releaseAll() }
        case .leftMouseDown,.rightMouseDown:
            // Mouse handling changes the first responder after this local monitor.
            DispatchQueue.main.async { [weak self] in self?.releaseIfEditing() }
        default: break
        }
        return false
    }
    func removeMonitor() {
        installed=false;keyboard?.releaseAll();menuDepth=0
        if let monitor { NSEvent.removeMonitor(monitor) };monitor=nil
        for observer in observers { NotificationCenter.default.removeObserver(observer) };observers.removeAll()
    }
    deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }
}

@MainActor struct ComputerKeyboardOctaveControls: View {
    let unit: Int
    @ObservedObject var store: SettingsStore = .shared
    @Environment(\.computerKeyboardAvailable) private var available
    private var octave: Int { store.profile.computerKeyboardOctaves[unit] }
    var body: some View {
        if available,unit<2 {
            VStack(spacing:1) {
                Text("OCT C\(octave)").font(.system(size:7,weight:.semibold,design:.monospaced))
                HStack(spacing:3) {
                    Button { store.profile.computerKeyboardOctaves[unit]-=1 } label: {
                        Text("−").frame(width:18,height:16).contentShape(Rectangle())
                    }.disabled(octave<=1).accessibilityLabel("Computertastatur Synth \(unit+1) Oktave tiefer")
                    Button { store.profile.computerKeyboardOctaves[unit]+=1 } label: {
                        Text("+").frame(width:18,height:16).contentShape(Rectangle())
                    }.disabled(octave>=8).accessibilityLabel("Computertastatur Synth \(unit+1) Oktave höher")
                }.font(.system(size:11,weight:.bold)).buttonStyle(.plain)
            }.frame(width:42,height:28)
                .accessibilityElement(children:.contain)
                .accessibilityValue("C\(octave)")
                .help("Computertastatur: C\(octave) bis F\(octave+1) · Y/X schaltet die Oktave des MIDI-Spielziels")
        }
    }
}
