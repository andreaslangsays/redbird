import XCTest
import AppKit
import RedbirdCore
@testable import Redbird

@MainActor private final class KeyboardTestWindow: NSWindow {
    var pretendKey=true
    var responder: NSResponder?
    override var isKeyWindow: Bool { pretendKey }
    override var firstResponder: NSResponder? { responder ?? super.firstResponder }
}
@MainActor final class ComputerKeyboardWindowTests: XCTestCase {
    private func event(_ window:NSWindow, type:NSEvent.EventType = .keyDown, code:UInt16=0, key:String="a", modifiers:NSEvent.ModifierFlags=[]) -> NSEvent {
        NSEvent.keyEvent(with:type,location:.zero,modifierFlags:modifiers,timestamp:0,windowNumber:window.windowNumber,context:nil,characters:key,charactersIgnoringModifiers:key,isARepeat:false,keyCode:code)!
    }
    func testRackCanChooseComputerTargetWithExternalMIDIStillDisabled() {
        let rig=MIDIRecordingRig();defer {rig.cleanup()}
        rig.store.profile.midi.enabled=false
        XCTAssertFalse(rig.store.selectMIDITarget(1))
        XCTAssertTrue(rig.store.selectMIDITarget(1,allowComputerKeyboard:true))
        XCTAssertEqual(rig.store.profile.midi.noteTarget,1)
        XCTAssertFalse(rig.store.profile.midi.enabled)
    }
    func testEventsAreScopedAndTextShortcutsFocusAndMenusReleaseKeys() {
        let rig=MIDIRecordingRig();defer {rig.cleanup()}
        let keyboard=ComputerKeyboardController(router:rig.router,store:rig.store)
        let view=ComputerKeyboardMonitorView();view.keyboard=keyboard
        let window=KeyboardTestWindow(contentRect:NSRect(x:0,y:0,width:160,height:80),styleMask:.titled,backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false;window.contentView=view
        let other=NSWindow(contentRect:.zero,styleMask:.titled,backing:.buffered,defer:false)
        other.isReleasedWhenClosed=false
        defer { view.removeMonitor();window.close();other.close() }
        XCTAssertFalse(view.handle(event(other)))
        XCTAssertTrue(view.handle(event(window)))
        XCTAssertEqual(rig.router.currentNote,36)
        XCTAssertFalse(view.handle(event(window,modifiers:.command)))
        XCTAssertNil(rig.router.currentNote)
        _=view.handle(event(window))
        window.responder=NSTextView()
        NotificationCenter.default.post(name:NSWindow.didUpdateNotification,object:window)
        XCTAssertNil(rig.router.currentNote)
        XCTAssertFalse(view.handle(event(window)))
        window.responder=nil
        _=view.handle(event(window))
        NotificationCenter.default.post(name:NSMenu.didBeginTrackingNotification,object:nil)
        XCTAssertNil(rig.router.currentNote);XCTAssertFalse(view.handle(event(window)))
        NotificationCenter.default.post(name:NSMenu.didEndTrackingNotification,object:nil)
        XCTAssertTrue(view.handle(event(window)))
        NotificationCenter.default.post(name:NSWindow.didResignKeyNotification,object:window)
        XCTAssertEqual(keyboard.heldKeyCount,0)
        XCTAssertFalse(view.handle(event(window,type:.keyUp)))
    }
    func testActiveRackAttachmentIsIdempotentAndReleasesPreviousWindowsKeys() {
        let first=MIDIRecordingRig(),second=MIDIRecordingRig()
        defer {first.cleanup();second.cleanup()}
        first.store.profile.midi.enabled=false;second.store.profile.midi.enabled=false
        let manager=MIDIManager()
        manager.attach(engine:first.engine,store:first.store)
        let keyboard=manager.computerKeyboard!
        _=keyboard.keyDown(code:0,characters:"a")
        manager.attach(engine:first.engine,store:first.store)
        XCTAssertTrue(manager.computerKeyboard === keyboard)
        XCTAssertEqual(keyboard.heldKeyCount,1)
        manager.attach(engine:second.engine,store:second.store)
        XCTAssertEqual(keyboard.heldKeyCount,0)
        XCTAssertFalse(manager.computerKeyboard === keyboard)
        _=manager.computerKeyboard?.keyDown(code:0,characters:"a")
        XCTAssertEqual(manager.computerKeyboard?.heldKeyCount,1)
        manager.panic();XCTAssertEqual(manager.computerKeyboard?.heldKeyCount,0)
    }
    func testSheetAppDeactivationAndDismantlingPreventStuckNotes() {
        let rig=MIDIRecordingRig();defer {rig.cleanup()}
        let keyboard=ComputerKeyboardController(router:rig.router,store:rig.store)
        let view=ComputerKeyboardMonitorView();view.keyboard=keyboard
        let window=KeyboardTestWindow(contentRect:NSRect(x:0,y:0,width:160,height:80),styleMask:.titled,backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false;window.contentView=view
        defer {view.removeMonitor();window.close()}
        for notification in [NSWindow.willBeginSheetNotification,NSApplication.willResignActiveNotification] {
            XCTAssertTrue(view.handle(event(window)))
            NotificationCenter.default.post(name:notification,object:notification==NSWindow.willBeginSheetNotification ? window : nil)
            XCTAssertNil(rig.router.currentNote)
        }
        _=view.handle(event(window));view.removeMonitor()
        XCTAssertNil(rig.router.currentNote)
        XCTAssertEqual(keyboard.heldKeyCount,0)
    }
}
