import XCTest
import SwiftUI
import AppKit
import RedbirdCore
@testable import Redbird

@MainActor final class TempoInputTests: XCTestCase {
    // A real field editor receives Space before the scene command can commit it.
    func testSpaceCommitsAndReleasesTempoEditorAndTogglesOnlyOnce() throws {
        let fixture = try makeFixture()
        defer { fixture.engine.shutdown(); fixture.window.close() }
        fixture.field.selectText(nil)
        let editor = try XCTUnwrap(fixture.field.currentEditor())
        editor.string = "137.5"
        sendKey(" ", code: 49, repeatKey: true, window: fixture.window)
        XCTAssertNotNil(fixture.field.currentEditor())
        XCTAssertFalse(fixture.engine.clock.isPlaying)
        sendKey(" ", code: 49, window: fixture.window)
        XCTAssertEqual(fixture.engine.clock.bpm, 137.5)
        XCTAssertNil(fixture.field.currentEditor())
        XCTAssertTrue(fixture.engine.clock.isPlaying)
        sendKey(" ", code: 49, repeatKey: true, window: fixture.window)
        XCTAssertTrue(fixture.engine.clock.isPlaying)
    }

    func testEnterCommitsAndEscapeCancelsWithoutStartingTransport() throws {
        let fixture = try makeFixture()
        defer { fixture.engine.shutdown(); fixture.window.close() }
        fixture.field.selectText(nil)
        try XCTUnwrap(fixture.field.currentEditor()).string = "145.2"
        sendKey("\r", code: 36, window: fixture.window)
        XCTAssertEqual(fixture.engine.clock.bpm, 145.2)
        XCTAssertNil(fixture.field.currentEditor())
        fixture.field.selectText(nil)
        try XCTUnwrap(fixture.field.currentEditor()).string = "200"
        sendKey("\u{1b}", code: 53, window: fixture.window)
        XCTAssertEqual(fixture.engine.clock.bpm, 145.2)
        XCTAssertNil(fixture.field.currentEditor())
        XCTAssertFalse(fixture.engine.clock.isPlaying)
    }

    func testModifiedSpaceDoesNotToggleOrReleaseTempoEditor() throws {
        let fixture = try makeFixture()
        defer { fixture.engine.shutdown(); fixture.window.close() }
        fixture.field.selectText(nil)
        let editor = try XCTUnwrap(fixture.field.currentEditor())
        editor.string = "123"
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.shift], timestamp: 0,
                                    windowNumber: fixture.window.windowNumber, context: nil, characters: " ",
                                    charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49)!
        if !fixture.window.performKeyEquivalent(with: event) { editor.keyDown(with: event) }
        XCTAssertNotNil(fixture.field.currentEditor())
        XCTAssertFalse(fixture.engine.clock.isPlaying)
    }

    func testInvalidSpaceKeepsTempoAndStillToggles() throws {
        let fixture = try makeFixture()
        defer { fixture.engine.shutdown(); fixture.window.close() }
        let original = fixture.engine.clock.bpm
        fixture.field.selectText(nil)
        try XCTUnwrap(fixture.field.currentEditor()).string = "not a tempo"
        sendKey(" ", code: 49, window: fixture.window)
        XCTAssertEqual(fixture.engine.clock.bpm, original)
        XCTAssertNil(fixture.field.currentEditor())
        XCTAssertTrue(fixture.engine.clock.isPlaying)
    }

    func testVerticalDragRaisesLowersAndClampsTempoWithoutEnteringTextEditing() throws {
        let fixture = try makeFixture()
        defer { fixture.engine.shutdown(); fixture.window.close() }
        fixture.engine.clock.bpm = 120
        drag(fixture.field, from: 10, to: 30, window: fixture.window)
        XCTAssertEqual(fixture.engine.clock.bpm, 140)
        XCTAssertNil(fixture.field.currentEditor())
        drag(fixture.field, from: 30, to: -400, window: fixture.window)
        XCTAssertEqual(fixture.engine.clock.bpm, 20)
        drag(fixture.field, from: 0, to: 500, window: fixture.window)
        XCTAssertEqual(fixture.engine.clock.bpm, 240)
        fixture.field.mouseDown(with: mouse(.leftMouseDown, y: 10, window: fixture.window))
        fixture.field.mouseUp(with: mouse(.leftMouseUp, y: 10, window: fixture.window))
        XCTAssertNotNil(fixture.field.currentEditor())
    }

    func testAudioUnitSpaceReleasesTempoAndReachesHostResponder() throws {
        let unit = try RackAudioUnit(componentDescription: RackAudioUnit.componentDescription, options: [])
        let engine = AudioEngine(startDevice: false, startPolling: false, audioUnit: unit)
        let fixture = try makeFixture(engine: engine)
        defer { engine.shutdown(); fixture.window.close() }
        let host = HostKeyResponder()
        fixture.field.nextResponder = host
        fixture.field.selectText(nil)
        let editor = try XCTUnwrap(fixture.field.currentEditor())
        editor.string = "133"
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                    windowNumber: fixture.window.windowNumber, context: nil, characters: " ",
                                    charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49)!
        editor.keyDown(with: event)
        XCTAssertEqual(engine.clock.bpm, 133)
        XCTAssertNil(fixture.field.currentEditor())
        XCTAssertFalse(engine.clock.isPlaying)
        XCTAssertEqual(host.keyCodes, [49])
    }

    func testAudioUnitKeyEquivalentCommitsBeforeHostCanHandleSpace() throws {
        let unit = try RackAudioUnit(componentDescription: RackAudioUnit.componentDescription, options: [])
        let engine = AudioEngine(startDevice: false, startPolling: false, audioUnit: unit)
        let fixture = try makeFixture(engine: engine)
        defer { engine.shutdown(); fixture.window.close() }
        fixture.field.selectText(nil)
        try XCTUnwrap(fixture.field.currentEditor()).string = "151"
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                    windowNumber: fixture.window.windowNumber, context: nil, characters: " ",
                                    charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49)!
        XCTAssertFalse(fixture.window.performKeyEquivalent(with: event), "The DAW must retain its Space shortcut")
        XCTAssertEqual(engine.clock.bpm, 151)
        XCTAssertNil(fixture.field.currentEditor())
        XCTAssertFalse(engine.clock.isPlaying)
    }

    func testOrdinaryTextFieldStillInsertsSpace() throws {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 50), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 150, height: 24))
        window.contentView = field
        field.selectText(nil)
        let editor = try XCTUnwrap(field.currentEditor())
        editor.string = "hello"
        editor.selectedRange = NSRange(location: 5, length: 0)
        sendKey(" ", code: 49, window: window)
        XCTAssertEqual(editor.string, "hello ")
        XCTAssertNotNil(field.currentEditor())
    }

    private class HostKeyResponder: NSResponder {
        var keyCodes: [UInt16] = []
        override func keyDown(with event: NSEvent) { keyCodes.append(event.keyCode) }
    }

    private func makeFixture(engine suppliedEngine: AudioEngine? = nil) throws -> (engine: AudioEngine, window: NSWindow, field: NSTextField) {
        _ = NSApplication.shared
        let engine = suppliedEngine ?? AudioEngine(startDevice: false, startPolling: false)
        let view = NSHostingView(rootView: RackWorkspaceTransport(engine: engine, clock: engine.clock)
            .environmentObject(RackMIDILearnSession()))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 60), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        func fields(_ view: NSView) -> [NSTextField] { (view as? NSTextField).map { [$0] } ?? view.subviews.flatMap(fields) }
        return (engine, window, try XCTUnwrap(fields(view).first { $0 is TempoTextField }))
    }

    private func sendKey(_ characters: String, code: UInt16, repeatKey: Bool = false, window: NSWindow) {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                    windowNumber: window.windowNumber, context: nil, characters: characters,
                                    charactersIgnoringModifiers: characters, isARepeat: repeatKey, keyCode: code)!
        if !window.performKeyEquivalent(with: event) { window.firstResponder?.keyDown(with: event) }
    }

    private func mouse(_ type: NSEvent.EventType, y: CGFloat, window: NSWindow) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: CGPoint(x: 10, y: y), modifierFlags: [], timestamp: 0,
                           windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    private func drag(_ field: NSTextField, from: CGFloat, to: CGFloat, window: NSWindow) {
        field.mouseDown(with: mouse(.leftMouseDown, y: from, window: window))
        field.mouseDragged(with: mouse(.leftMouseDragged, y: to, window: window))
        field.mouseUp(with: mouse(.leftMouseUp, y: to, window: window))
    }
}
