import XCTest
import AppKit
import SwiftUI
import RedbirdCore
@testable import Redbird

@MainActor final class PianoRollSafetyTests: XCTestCase {
    func testDeleteRequiresCommandBackspaceFocusAndNoRepeat() {
        XCTAssertTrue(PianoRollDeleteShortcut.matches(keyCode: 51, modifiers: .command, isRepeat: false))
        XCTAssertFalse(PianoRollDeleteShortcut.matches(keyCode: 51, modifiers: [], isRepeat: false))
        XCTAssertFalse(PianoRollDeleteShortcut.matches(keyCode: 51, modifiers: [.command, .shift], isRepeat: false))
        XCTAssertFalse(PianoRollDeleteShortcut.matches(keyCode: 51, modifiers: .command, isRepeat: true))
        let view = PianoRollInputView()
        let other = PianoRollInputView()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
        let content = NSView(frame: window.contentLayoutRect)
        content.addSubview(view); content.addSubview(other); window.contentView = content
        var deletions = 0
        view.onDelete = { deletions += 1 }
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "\u{7f}", charactersIgnoringModifiers: "\u{7f}", isARepeat: false, keyCode: 51)!
        window.makeFirstResponder(other)
        XCTAssertFalse(view.performKeyEquivalent(with: event))
        window.makeFirstResponder(view)
        XCTAssertTrue(view.performKeyEquivalent(with: event))
        XCTAssertEqual(deletions, 1)
        let field = NSTextView()
        content.addSubview(field); window.makeFirstResponder(field)
        XCTAssertFalse(view.performKeyEquivalent(with: event))
        XCTAssertEqual(deletions, 1)
    }

    func testClassicGesturePreservesConcurrentRecordingAndCancelsOnViewportChange() throws {
        let state = TB303State()
        state.currentPattern = TB303Pattern.empty()
        state.currentPattern.stepCount = 64
        let host = NSHostingView(rootView: PianoRollEditor(state: state, playback: PlaybackIndicator(), audition: { _ in }, columnWidth: 62))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1072, height: RackDesignLayout.pianoHeight), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = host; window.orderFront(nil)
        defer { window.orderOut(nil) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.1)); host.layoutSubtreeIfNeeded()
        func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
        let views = descendants(host)
        let surface = try XCTUnwrap(views.compactMap { $0 as? PianoRollInputView }.first)
        var point = CGPoint(x: 70, y: 245)
        func mouse(_ type: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: surface.convert(point, to: nil), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }
        surface.mouseDown(with: mouse(.leftMouseDown))
        state.editPianoStep(4, midiNote: 38)
        surface.mouseUp(with: mouse(.leftMouseUp))
        XCTAssertFalse(state.currentPattern.steps[4].isRest, "Recording must survive a concurrent canvas gesture")
        RunLoop.main.run(until: Date().addingTimeInterval(0.05)); host.layoutSubtreeIfNeeded()
        let before = state.currentPattern
        point = CGPoint(x: 132, y: 245)
        surface.mouseDown(with: mouse(.leftMouseDown))
        let scroll = try XCTUnwrap(views.compactMap { $0 as? NSScrollView }.first { ($0.documentView?.frame.width ?? 0) > $0.contentView.bounds.width + 100 })
        scroll.contentView.scroll(to: CGPoint(x: 200, y: scroll.contentView.bounds.origin.y))
        NotificationCenter.default.post(name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        surface.mouseUp(with: mouse(.leftMouseUp))
        XCTAssertEqual(state.currentPattern, before, "Viewport movement must cancel pending insertion")
    }

    func testClassicClickSelectsAndHorizontalMoveProtectsOccupiedStep() {
        var pattern = TB303Pattern.empty()
        pattern.steps[0] = TB303Step(stepIndex: 0, note: 0)
        pattern.steps[2] = TB303Step(stepIndex: 2, note: 4)
        var editor = StepPianoRollEditorState()
        editor.begin(at: CGPoint(x: 10, y: 245), pattern: pattern, patternIndex: 0, columnWidth: 100, noteHeight: 10)
        XCTAssertEqual(editor.selectedStep, 0)
        let selected = editor.end(at: CGPoint(x: 10, y: 245), patternIndex: 0, columnWidth: 100, noteHeight: 10)
        XCTAssertEqual(selected, pattern)
        editor.begin(at: CGPoint(x: 10, y: 245), pattern: pattern, patternIndex: 0, columnWidth: 100, noteHeight: 10)
        let moved = editor.end(at: CGPoint(x: 110, y: 235), patternIndex: 0, columnWidth: 100, noteHeight: 10)!
        XCTAssertTrue(moved.steps[0].isRest)
        XCTAssertEqual(moved.steps[1].midiNoteNumber, 37)
        XCTAssertEqual(moved.steps[1].stepIndex, 1)
        editor.begin(at: CGPoint(x: 10, y: 245), pattern: pattern, patternIndex: 0, columnWidth: 100, noteHeight: 10)
        let blocked = editor.end(at: CGPoint(x: 210, y: 245), patternIndex: 0, columnWidth: 100, noteHeight: 10)!
        XCTAssertEqual(blocked, pattern)
    }

    func testClassicMinimumGateRemainsSelectableAtItsVisibleRightEdge() {
        var pattern = TB303Pattern.empty()
        pattern.steps[0] = TB303Step(stepIndex: 0)
        pattern.steps[0].gateFraction = 0.05
        var editor = StepPianoRollEditorState()
        editor.begin(at: CGPoint(x: 5, y: 245), pattern: pattern, patternIndex: 0, columnWidth: 62, noteHeight: 10)
        XCTAssertEqual(editor.selectedStep, 0)
    }

    func testClassicDrawingRemembersGateAndCancelDoesNotInsert() {
        let pattern = TB303Pattern.empty()
        var editor = StepPianoRollEditorState()
        editor.begin(at: CGPoint(x: 110, y: 245), pattern: pattern, patternIndex: 0, columnWidth: 100, noteHeight: 10)
        let drawn = editor.end(at: CGPoint(x: 175, y: 245), patternIndex: 0, columnWidth: 100, noteHeight: 10)!
        XCTAssertEqual(drawn.steps[1].gateFraction, 0.75, accuracy: 0.001)
        editor.begin(at: CGPoint(x: 210, y: 245), pattern: drawn, patternIndex: 0, columnWidth: 100, noteHeight: 10)
        let clicked = editor.end(at: CGPoint(x: 210, y: 245), patternIndex: 0, columnWidth: 100, noteHeight: 10)!
        XCTAssertEqual(clicked.steps[2].gateFraction, 0.75, accuracy: 0.001)
        editor.begin(at: CGPoint(x: 310, y: 245), pattern: clicked, patternIndex: 0, columnWidth: 100, noteHeight: 10)
        editor.cancel()
        XCTAssertNil(editor.end(at: CGPoint(x: 380, y: 245), patternIndex: 0, columnWidth: 100, noteHeight: 10))
    }
}
