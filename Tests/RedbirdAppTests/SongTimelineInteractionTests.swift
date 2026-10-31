import AppKit
import Combine
import RedbirdCore
import SwiftUI
import XCTest
@testable import Redbird

@MainActor final class SongTimelineInteractionTests: XCTestCase {
    private func layout(_ state: SongState, scale: Double = 32, grid: Double = 4) -> SongTimelineLayout {
        .init(arrangement: state.arrangement, pointsPerBeat: scale, raster: grid,
              patterns: [0,0,0,0], lengths: Array(repeating: Array(repeating: 4, count: 32), count: 4))
    }
    func testInsertionUsesContainingBarIncludingSecondHalfAtEveryZoom() throws {
        for scale in [12.0,32,96] {
            let state = SongState()
            let editor = SongTimelineInteraction(state: state)
            let geometry = layout(state, scale: scale)
            editor.begin(at: CGPoint(x: 7.9 * scale, y: 26), layout: geometry)
            XCTAssertTrue(state.arrangement.tracks[0].isEmpty)
            XCTAssertEqual(editor.preview?.block.startBeat, 4)
            editor.end(at: CGPoint(x: 7.9 * scale, y: 26))
            XCTAssertEqual(state.arrangement.tracks[0].first?.startBeat, 4)
        }
    }
    func testMoveUsesFrozenAnchorAndPublishesOnlyOnceOnRelease() throws {
        let state = SongState()
        let id = try XCTUnwrap(state.insert(unit: 0, pattern: 3, startBeat: 4, durationBeats: 8))
        let editor = SongTimelineInteraction(state: state)
        let geometry = layout(state)
        var publications = 0
        let subscription = state.$arrangement.dropFirst().sink { _ in publications += 1 }
        editor.begin(at: CGPoint(x: 10 * 32, y: 26), layout: geometry)
        for x in stride(from: 320.0, through: 448, by: 2) { editor.drag(to: CGPoint(x: x, y: 26)) }
        XCTAssertEqual(editor.preview?.block.startBeat, 8)
        XCTAssertEqual(publications, 0)
        editor.end(at: CGPoint(x: 448, y: 26))
        XCTAssertEqual(publications, 1)
        XCTAssertEqual(state.block(id: id)?.block.startBeat, 8)
        state.undo(); XCTAssertEqual(state.block(id: id)?.block.startBeat, 4)
        withExtendedLifetime(subscription) {}
    }
    func testResizeBackAndForthNeverAccumulatesPreviewGeometry() throws {
        let state = SongState()
        let id = try XCTUnwrap(state.insert(unit: 0, pattern: 0, startBeat: 4, durationBeats: 4))
        let editor = SongTimelineInteraction(state: state)
        editor.begin(at: CGPoint(x: 8 * 32 - 2, y: 26), layout: layout(state))
        for delta in [128.0,256,128,0,-128,128] {
            editor.drag(to: CGPoint(x: 254 + delta, y: 26))
            XCTAssertEqual(editor.preview?.block.durationBeats, max(4,4 + (delta / 128).rounded() * 4))
            XCTAssertEqual(state.block(id: id)?.block.durationBeats, 4)
        }
        editor.end(at: CGPoint(x: 382, y: 26))
        XCTAssertEqual(state.block(id: id)?.block.durationBeats, 8)
    }
    func testOffGridMoveAndCancelDoNotJumpOrPublish() throws {
        let state = SongState()
        let id = try XCTUnwrap(state.insert(unit: 1, pattern: 0, startBeat: 2, durationBeats: 3))
        let editor = SongTimelineInteraction(state: state)
        editor.begin(at: CGPoint(x: 80, y: 78), layout: layout(state))
        editor.drag(to: CGPoint(x: 84, y: 78))
        XCTAssertEqual(editor.preview?.block.startBeat, 2)
        editor.drag(to: CGPoint(x: 208, y: 78))
        XCTAssertEqual(editor.preview?.block.startBeat, 6)
        editor.cancel()
        XCTAssertNil(editor.preview)
        XCTAssertEqual(state.block(id: id)?.block.startBeat, 2)
    }
    func testExternalSourceEditCancelsGestureAndCollisionNeverPublishes() throws {
        let state = SongState()
        let id = try XCTUnwrap(state.insert(unit: 0, pattern: 0, startBeat: 0, durationBeats: 4))
        _ = state.insert(unit: 0, pattern: 1, startBeat: 4, durationBeats: 4)
        let editor = SongTimelineInteraction(state: state)
        editor.begin(at: CGPoint(x: 20, y: 26), layout: layout(state))
        editor.drag(to: CGPoint(x: 148, y: 26))
        XCTAssertEqual(editor.preview?.valid, false)
        editor.end(at: CGPoint(x: 148, y: 26))
        XCTAssertEqual(state.block(id: id)?.block.startBeat, 0)
        editor.begin(at: CGPoint(x: 20, y: 26), layout: layout(state))
        state.setPattern(id: id, pattern: 27)
        editor.end(at: CGPoint(x: 276, y: 26))
        XCTAssertEqual(state.block(id: id)?.block.pattern, 27)
        XCTAssertEqual(state.block(id: id)?.block.startBeat, 0)
    }
    func testClickRequestsPatternChooserDoubleClickOpensSourceWithoutChangingClip() throws {
        let state = SongState()
        let id = try XCTUnwrap(state.insert(unit: 2, pattern: 3, startBeat: 4, durationBeats: 8))
        let editor = SongTimelineInteraction(state: state)
        var choices: [UInt32] = [], sources: [UInt32] = []
        editor.onEditPattern = { choices.append($0) }
        editor.onOpenSource = { sources.append($0) }
        editor.begin(at: CGPoint(x: 160, y: 130), layout: layout(state))
        editor.end(at: CGPoint(x: 160, y: 130))
        XCTAssertEqual(choices, [id])
        editor.begin(at: CGPoint(x: 160, y: 130), layout: layout(state), clickCount: 2)
        editor.end(at: CGPoint(x: 160, y: 130))
        XCTAssertEqual(sources, [id])
        XCTAssertTrue(state.setPattern(id: id, pattern: 26))
        XCTAssertEqual(state.block(id: id)?.block.startBeat, 4)
        XCTAssertEqual(state.block(id: id)?.block.durationBeats, 8)
        state.undo(); XCTAssertEqual(state.block(id: id)?.block.pattern, 3)
    }
    func testHoverAndSlotPaletteAreStableAndDoNotEditSong() {
        let state = SongState()
        let editor = SongTimelineInteraction(state: state)
        let before = state.arrangement
        let geometry = layout(state)
        editor.hover(at: CGPoint(x: 220, y: 26), layout: geometry)
        XCTAssertEqual(editor.hovered, .empty(unit: 0, beat: 4))
        editor.hover(at: CGPoint(x: 230, y: 26), layout: geometry)
        XCTAssertEqual(state.arrangement, before)
        XCTAssertEqual(Set((0..<32).map { SongPatternTint(slot: $0) }).count, 32)
        XCTAssertEqual(SongPatternTint(slot: 3), SongPatternTint(slot: 3))
    }
}

extension SongTimelineInteractionTests {
    func testNativeMouseCoordinatesRemainStableWhenDocumentIsScrolledAndBlockMoves() throws {
        let state = SongState()
        let id = try XCTUnwrap(state.insert(unit: 0, pattern: 3, startBeat: 8, durationBeats: 4))
        let editor = SongTimelineInteraction(state: state)
        let surface = SongTimelineInputView(frame: NSRect(x: 0, y: 0, width: 2000, height: 208))
        surface.configure(interaction: editor, layout: layout(state))
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 208))
        scroll.documentView = surface; scroll.hasHorizontalScroller = true
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 600, height: 260), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = scroll; window.orderBack(nil)
        defer { window.orderOut(nil) }
        scroll.contentView.scroll(to: CGPoint(x: 200, y: 0))
        func event(_ kind: NSEvent.EventType, x: Double) -> NSEvent {
            NSEvent.mouseEvent(with: kind, location: surface.convert(CGPoint(x: x, y: 26), to: nil), modifierFlags: [], timestamp: 0,
                              windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }
        surface.mouseDown(with: event(.leftMouseDown, x: 350))
        surface.mouseDragged(with: event(.leftMouseDragged, x: 478))
        // Simulate SwiftUI re-rendering a preview: the same full-lane input bounds persist.
        surface.configure(interaction: editor, layout: layout(state))
        surface.mouseDragged(with: event(.leftMouseDragged, x: 350))
        XCTAssertEqual(editor.preview?.block.startBeat, 8)
        surface.mouseDragged(with: event(.leftMouseDragged, x: 478))
        surface.mouseUp(with: event(.leftMouseUp, x: 478))
        XCTAssertEqual(state.block(id: id)?.block.startBeat, 12)
    }
}

extension SongTimelineInteractionTests {
    func testMountedPanelUsesOneStationarySurfaceAcrossPreviewAndCommit() throws {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: "rackSongExpanded")
        defaults.set(true, forKey: "rackSongExpanded")
        defer { if let previous { defaults.set(previous, forKey: "rackSongExpanded") } else { defaults.removeObject(forKey: "rackSongExpanded") } }
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        let id = try XCTUnwrap(engine.songState.insert(unit: 0, pattern: 3, startBeat: 0, durationBeats: 4))
        _ = engine.songState.insert(unit: 1, pattern: 26, startBeat: 4, durationBeats: 8)
        _ = engine.songState.insert(unit: 2, pattern: 8, startBeat: 0, durationBeats: 8)
        _ = engine.songState.insert(unit: 3, pattern: 17, startBeat: 8, durationBeats: 4)
        let host = NSHostingView(rootView: SongArrangementPanel(engine: engine).environmentObject(RackMIDILearnSession()))
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 1476, height: 390), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host; window.orderBack(nil)
        defer { window.orderOut(nil) }
        func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)); host.layoutSubtreeIfNeeded() }
        func surfaces(_ node: NSView) -> [SongTimelineInputView] {
            ((node as? SongTimelineInputView).map { [$0] } ?? []) + node.subviews.flatMap(surfaces)
        }
        settle()
        let surface = try XCTUnwrap(surfaces(host).first)
        XCTAssertEqual(surfaces(host).count, 1)
        let originalFrame = surface.frame
        func event(_ kind: NSEvent.EventType, x: Double) -> NSEvent {
            NSEvent.mouseEvent(with: kind, location: surface.convert(CGPoint(x: x, y: 26), to: nil), modifierFlags: [], timestamp: 0,
                              windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }
        surface.mouseDown(with: event(.leftMouseDown, x: 126))
        for x in [254.0,382,254,126,254] {
            surface.mouseDragged(with: event(.leftMouseDragged, x: x)); settle()
            XCTAssertTrue(surfaces(host).first === surface)
            XCTAssertEqual(surface.frame, originalFrame, "The handle must never transform the input surface")
            XCTAssertEqual(engine.songState.block(id: id)?.block.durationBeats, 4)
        }
        surface.mouseUp(with: event(.leftMouseUp, x: 254)); settle()
        XCTAssertEqual(engine.songState.block(id: id)?.block.durationBeats, 8)
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: "/tmp/redbird-song-interaction-panel.png"))
    }
}

extension SongTimelineInteractionTests {
    func testNativeClickOpensChooserAndReplacementPreservesClipGeometry() throws {
        let state = SongState()
        let id = try XCTUnwrap(state.insert(unit: 0, pattern: 3, startBeat: 0, durationBeats: 8))
        let editor = SongTimelineInteraction(state: state)
        let surface = SongTimelineInputView(frame: NSRect(x: 0, y: 0, width: 1200, height: 208))
        surface.configure(interaction: editor, layout: layout(state))
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 600, height: 208), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = surface; window.makeKeyAndOrderFront(nil)
        defer { surface.stop(); window.orderOut(nil) }
        func event(_ kind: NSEvent.EventType, clicks: Int = 1) -> NSEvent {
            NSEvent.mouseEvent(with: kind, location: surface.convert(CGPoint(x: 20, y: 26), to: nil), modifierFlags: [], timestamp: 0,
                              windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: clicks, pressure: 1)!
        }
        surface.mouseDown(with: event(.leftMouseDown)); surface.mouseUp(with: event(.leftMouseUp))
        RunLoop.main.run(until: Date().addingTimeInterval(NSEvent.doubleClickInterval + 0.15))
        let popover = try XCTUnwrap(surface.patternPopover)
        XCTAssertTrue(popover.isShown)
        let controller = try XCTUnwrap(popover.contentViewController as? NSHostingController<SongPatternChooser>)
        controller.rootView.choose(26)
        XCTAssertEqual(state.block(id: id)?.block.pattern, 26)
        XCTAssertEqual(state.block(id: id)?.block.startBeat, 0)
        XCTAssertEqual(state.block(id: id)?.block.durationBeats, 8)
        XCTAssertNil(surface.patternPopover)
        state.undo(); XCTAssertEqual(state.block(id: id)?.block.pattern, 3)
        surface.configure(interaction: editor, layout: layout(state))
        var opened: [UInt32] = []
        editor.onOpenSource = { opened.append($0) }
        surface.mouseDown(with: event(.leftMouseDown)); surface.mouseUp(with: event(.leftMouseUp))
        surface.mouseDown(with: event(.leftMouseDown, clicks: 2)); surface.mouseUp(with: event(.leftMouseUp, clicks: 2))
        RunLoop.main.run(until: Date().addingTimeInterval(NSEvent.doubleClickInterval + 0.15))
        XCTAssertEqual(opened, [id])
        XCTAssertNil(surface.patternPopover, "Single-click chooser must not swallow a source double-click")
    }
}

extension SongTimelineInteractionTests {
    func testHoverCannotKeepAnOldInsertionGhostInsideAResizedBlock() throws {
        let state = SongState()
        _ = try XCTUnwrap(state.insert(unit: 0, pattern: 3, startBeat: 0, durationBeats: 4))
        let editor = SongTimelineInteraction(state: state)
        let previous = layout(state)
        editor.begin(at: CGPoint(x: 126, y: 26), layout: previous)
        editor.end(at: CGPoint(x: 254, y: 26))
        // mouseUp can precede SwiftUI's NSViewRepresentable layout refresh.
        editor.hover(at: CGPoint(x: 254, y: 26), layout: previous)
        XCTAssertNil(editor.hovered)
    }
}

extension SongTimelineInteractionTests {
    func testDelayedChooserDoesNotAppearAfterFocusMovedToTextField() throws {
        let state = SongState()
        _ = state.insert(unit: 0, pattern: 3, startBeat: 0, durationBeats: 8)
        let editor = SongTimelineInteraction(state: state)
        let surface = SongTimelineInputView(frame: NSRect(x: 0, y: 0, width: 600, height: 208))
        surface.configure(interaction: editor, layout: layout(state))
        let field = NSTextField(string: "Typing")
        field.frame = NSRect(x: 300, y: 140, width: 100, height: 24)
        surface.addSubview(field)
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 600, height: 208), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = surface; window.makeKeyAndOrderFront(nil)
        defer { surface.stop(); window.orderOut(nil) }
        func event(_ kind: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with: kind, location: surface.convert(CGPoint(x: 20, y: 26), to: nil), modifierFlags: [], timestamp: 0,
                              windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }
        surface.mouseDown(with: event(.leftMouseDown)); surface.mouseUp(with: event(.leftMouseUp))
        XCTAssertTrue(window.makeFirstResponder(field))
        RunLoop.main.run(until: Date().addingTimeInterval(NSEvent.doubleClickInterval + 0.15))
        XCTAssertNil(surface.patternPopover)
        surface.mouseDown(with: event(.leftMouseDown))
        XCTAssertNotNil(editor.preview)
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
        XCTAssertNil(editor.preview)
    }
}

extension SongTimelineInteractionTests {
    func testLoadingIdenticalArrangementCancelsOldGestureAndKeepsLoadHistoryEmpty() throws {
        let state = SongState()
        let id = try XCTUnwrap(state.insert(unit: 0, pattern: 3, startBeat: 0, durationBeats: 4))
        let editor = SongTimelineInteraction(state: state)
        editor.begin(at: CGPoint(x: 20, y: 26), layout: layout(state))
        XCTAssertTrue(state.load(state.arrangement))
        editor.end(at: CGPoint(x: 148, y: 26))
        XCTAssertEqual(state.block(id: id)?.block.startBeat, 0)
        XCTAssertFalse(state.canUndo)
    }
}

extension SongTimelineInteractionTests {
    func testAccessibilityPatternActionSelectsAndFocusesItsTarget() throws {
        let state = SongState()
        let id = try XCTUnwrap(state.insert(unit: 0, pattern: 3, startBeat: 0, durationBeats: 8))
        let editor = SongTimelineInteraction(state: state)
        let surface = SongTimelineInputView(frame: NSRect(x: 0, y: 0, width: 600, height: 208))
        surface.configure(interaction: editor, layout: layout(state))
        let field = NSTextField(string: "Typing")
        field.frame = NSRect(x: 300, y: 140, width: 100, height: 24); surface.addSubview(field)
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 600, height: 208), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = surface; window.orderBack(nil)
        defer { surface.stop(); window.orderOut(nil) }
        state.select(id: nil); _ = window.makeFirstResponder(field)
        editor.onEditPattern?(id)
        XCTAssertEqual(state.selectedBlockID, id)
        XCTAssertTrue(window.firstResponder === surface)
    }

    func testDeletingBlockViaPopoverOptionClickContextMenuAndBackspace() throws {
        let state = SongState()
        let b1 = try XCTUnwrap(state.insert(unit: 0, pattern: 3, startBeat: 0, durationBeats: 4))
        let b2 = try XCTUnwrap(state.insert(unit: 0, pattern: 4, startBeat: 4, durationBeats: 4))
        let b3 = try XCTUnwrap(state.insert(unit: 0, pattern: 5, startBeat: 8, durationBeats: 4))
        let b4 = try XCTUnwrap(state.insert(unit: 0, pattern: 6, startBeat: 12, durationBeats: 4))
        let editor = SongTimelineInteraction(state: state)
        let surface = SongTimelineInputView(frame: NSRect(x: 0, y: 0, width: 1200, height: 208))
        surface.configure(interaction: editor, layout: layout(state))
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 800, height: 208), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = surface; window.makeKeyAndOrderFront(nil)
        defer { surface.stop(); window.orderOut(nil) }

        func mouse(_ kind: NSEvent.EventType, x: Double, flags: NSEvent.ModifierFlags = []) -> NSEvent {
            NSEvent.mouseEvent(with: kind, location: surface.convert(CGPoint(x: x, y: 26), to: nil), modifierFlags: flags, timestamp: 0,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }

        // 1. Delete via single-click popover "Entfernen" action
        surface.mouseDown(with: mouse(.leftMouseDown, x: 20))
        surface.mouseUp(with: mouse(.leftMouseUp, x: 20))
        RunLoop.main.run(until: Date().addingTimeInterval(NSEvent.doubleClickInterval + 0.15))
        let popover = try XCTUnwrap(surface.patternPopover)
        let controller = try XCTUnwrap(popover.contentViewController as? NSHostingController<SongPatternChooser>)
        controller.rootView.onDelete?()
        XCTAssertNil(state.block(id: b1))
        XCTAssertNil(surface.patternPopover)

        // 2. Delete via Option-click (⌥-Klick)
        surface.configure(interaction: editor, layout: layout(state))
        surface.mouseDown(with: mouse(.leftMouseDown, x: 148, flags: [.option]))
        XCTAssertNil(state.block(id: b2))

        // 3. Delete via plain Backspace (keyCode 51 without ⌘)
        surface.configure(interaction: editor, layout: layout(state))
        state.select(id: b3)
        let backspace = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                       windowNumber: window.windowNumber, context: nil, characters: "\u{7f}",
                                                       charactersIgnoringModifiers: "\u{7f}", isARepeat: false, keyCode: 51))
        surface.keyDown(with: backspace)
        XCTAssertNil(state.block(id: b3))

        // 4. Delete via Right-Click Context Menu ("Block entfernen")
        surface.configure(interaction: editor, layout: layout(state))
        let menu = try XCTUnwrap(surface.contextMenu(at: CGPoint(x: 404, y: 26)))
        let deleteItem = try XCTUnwrap(menu.items.first { $0.title == "Block entfernen" })
        _ = deleteItem.target?.perform(deleteItem.action, with: deleteItem)
        XCTAssertNil(state.block(id: b4))
        XCTAssertTrue(state.arrangement.tracks[0].isEmpty)

        // Undo restores b4
        state.undo()
        XCTAssertNotNil(state.block(id: b4))
    }
}
