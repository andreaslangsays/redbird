import AppKit
import Combine
import SwiftUI
import XCTest
import RedbirdCore
@testable import Redbird

@MainActor final class SongStateTests: XCTestCase {
    func testInsertMoveResizeAndDuplicateKeepReferencesAndStableIDs() throws {
        let state = SongState()
        let id = try XCTUnwrap(state.insert(unit: 1, pattern: 19, startBeat: 2, durationBeats: 3))
        XCTAssertTrue(state.move(id: id, startBeat: 6))
        XCTAssertTrue(state.resize(id: id, durationBeats: 5))
        let copy = try XCTUnwrap(state.duplicate(id: id))
        XCTAssertNotEqual(id, copy)
        XCTAssertEqual(state.arrangement.tracks[1].map(\.pattern), [19, 19])
        XCTAssertEqual(state.arrangement.tracks[1].map(\.startBeat), [6, 11])
        XCTAssertEqual(state.arrangement.tracks[1].map(\.durationBeats), [5, 5])
        XCTAssertEqual(state.arrangement.tracks[1][0].id, id)
    }

    func testInvalidEditsRejectWithoutPublishingOrOverwriting() throws {
        let state = SongState()
        let id = try XCTUnwrap(state.insert(unit: 0, pattern: 0, startBeat: 0, durationBeats: 4))
        _ = state.insert(unit: 0, pattern: 1, startBeat: 4, durationBeats: 4)
        let before = state.arrangement
        var publications = 0
        let subscription = state.$arrangement.dropFirst().sink { _ in publications += 1 }
        XCTAssertFalse(state.move(id: id, startBeat: 2))
        XCTAssertFalse(state.resize(id: id, durationBeats: 5))
        XCTAssertNil(state.insert(unit: 4, pattern: 0, startBeat: 0, durationBeats: 4))
        XCTAssertNil(state.insert(unit: 0, pattern: 32, startBeat: 8, durationBeats: 4))
        XCTAssertNil(state.insert(unit: 0, pattern: 0, startBeat: .nan, durationBeats: 4))
        XCTAssertEqual(state.arrangement, before)
        XCTAssertEqual(publications, 0)
        XCTAssertNotNil(state.error)
        withExtendedLifetime(subscription) {}
    }

    func testUndoRedoAndNewEditDiscardRedo() throws {
        let state = SongState()
        let id = try XCTUnwrap(state.insert(unit: 2, pattern: 5, startBeat: 0, durationBeats: 4))
        XCTAssertTrue(state.resize(id: id, durationBeats: 8))
        state.undo()
        XCTAssertEqual(state.arrangement.tracks[2][0].durationBeats, 4)
        state.redo()
        XCTAssertEqual(state.arrangement.tracks[2][0].durationBeats, 8)
        state.undo()
        XCTAssertTrue(state.setPattern(id: id, pattern: 6))
        XCTAssertFalse(state.canRedo)
        state.select(id: id)
        XCTAssertTrue(state.deleteSelected())
        XCTAssertTrue(state.arrangement.tracks[2].isEmpty)
        state.undo()
        XCTAssertEqual(state.arrangement.tracks[2][0].id, id)
    }

    func testCapacityAndIDsAreGlobal() throws {
        let state = SongState()
        for index in 0..<256 {
            XCTAssertNotNil(state.insert(unit: 0, pattern: 0, startBeat: Double(index), durationBeats: 1))
        }
        XCTAssertNil(state.insert(unit: 0, pattern: 0, startBeat: 256, durationBeats: 1))
        let other = try XCTUnwrap(state.insert(unit: 1, pattern: 0, startBeat: 0, durationBeats: 1))
        XCTAssertFalse(state.arrangement.tracks[0].contains { $0.id == other })
    }

    func testSeedIsAtomicAndRepeatResizesOneReference() throws {
        let state = SongState()
        var publications = 0
        let subscription = state.$arrangement.dropFirst().sink { _ in publications += 1 }
        XCTAssertTrue(state.seed(patterns: [0, 8, 16, 24], lengths: [4, 3, 2, 1]))
        XCTAssertEqual(publications, 1)
        XCTAssertEqual(state.arrangement.tracks.map { $0[0].pattern }, [0, 8, 16, 24])
        XCTAssertEqual(state.arrangement.tracks.map { $0[0].durationBeats }, [4, 3, 2, 1])
        let id = state.arrangement.tracks[1][0].id
        XCTAssertTrue(state.repeatBlock(id: id, patternLength: 3, count: 3))
        XCTAssertEqual(state.arrangement.tracks[1].count, 1)
        XCTAssertEqual(state.arrangement.tracks[1][0].durationBeats, 9)
        XCTAssertEqual(publications, 2)
        withExtendedLifetime(subscription) {}
    }

    func testLoadRejectsDuplicateIDsAndResetsHistoryOnlyOnSuccess() throws {
        let state = SongState()
        let id = try XCTUnwrap(state.insert(unit: 0, pattern: 0, startBeat: 0, durationBeats: 4))
        var invalid = state.arrangement
        invalid.tracks[1] = [SongBlock(id: id, pattern: 1, startBeat: 0, durationBeats: 4)]
        XCTAssertFalse(state.load(invalid))
        XCTAssertTrue(state.canUndo)
        XCTAssertTrue(state.load(SongArrangement()))
        XCTAssertFalse(state.canUndo)
        XCTAssertFalse(state.canRedo)
    }

    func testExpandedPanelRendersFourLanesAtRackWidthWithoutVerticalScroller() throws {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: "rackSongExpanded")
        defaults.set(true, forKey: "rackSongExpanded")
        defer {
            if let previous { defaults.set(previous, forKey: "rackSongExpanded") }
            else { defaults.removeObject(forKey: "rackSongExpanded") }
        }
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        let first = try XCTUnwrap(engine.songState.insert(unit: 0, pattern: 0, startBeat: 0, durationBeats: 8))
        XCTAssertNotNil(engine.songState.insert(unit: 1, pattern: 9, startBeat: 2, durationBeats: 6))
        XCTAssertNotNil(engine.songState.insert(unit: 2, pattern: 18, startBeat: 0, durationBeats: 2))
        XCTAssertNotNil(engine.songState.insert(unit: 2, pattern: 18, startBeat: 4, durationBeats: 4))
        XCTAssertNotNil(engine.songState.insert(unit: 3, pattern: 27, startBeat: 8, durationBeats: 4))
        engine.songState.select(id: first)
        engine.songState.setMode(.song)
        engine.songState.playheadBeat = 3
        let view = NSHostingView(rootView: SongArrangementPanel(engine: engine)
            .environmentObject(RackMIDILearnSession()))
        let size = NSSize(width: 1476, height: SongArrangementPanel.expandedHeight)
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -10000, y: -10000), size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(view.fittingSize.width, 1476, accuracy: 1)
        XCTAssertEqual(view.fittingSize.height, SongArrangementPanel.expandedHeight, accuracy: 1)
        func scrollViews(_ node: NSView) -> [NSScrollView] {
            ((node as? NSScrollView).map { [$0] } ?? []) + node.subviews.flatMap(scrollViews)
        }
        let scrolls = scrollViews(view)
        XCTAssertEqual(scrolls.filter(\.hasHorizontalScroller).count, 1)
        XCTAssertFalse(scrolls.contains { $0.hasVerticalScroller }, "The outer rack owns vertical scrolling")
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        XCTAssertGreaterThan(png.count, 1000)
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let output = root.appendingPathComponent(".build/song-panel.png")
        try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
        try png.write(to: output)
    }


    func testOpeningSongSourceSelectsPatternAndPublishesEveryEditorRequest() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        XCTAssertTrue(engine.songState.setMode(.song))
        var requests: [SongSourceEditorRequest] = []
        let subscription = engine.songState.$sourceEditorRequest.compactMap { $0 }.sink { requests.append($0) }
        engine.openSongPattern(unit: 1, pattern: 20)
        XCTAssertEqual(engine.synth2State.activePatternIndex, 20)
        XCTAssertEqual(requests.last?.unit, 1)
        engine.openSongPattern(unit: 1, pattern: 20)
        XCTAssertEqual(requests.count, 2, "A repeated double-click must reopen a closed source editor")
        XCTAssertNotEqual(requests[0].requestID, requests[1].requestID)
        engine.openSongPattern(unit: 3, pattern: 29)
        XCTAssertEqual(engine.tr909State.activePatternIndex, 29)
        XCTAssertEqual(requests.last?.unit, 3)
        engine.openSongPattern(unit: 4, pattern: 0)
        engine.openSongPattern(unit: 0, pattern: 32)
        XCTAssertEqual(requests.count, 3)
        XCTAssertEqual(engine.songState.arrangement.mode, .song)
        withExtendedLifetime(subscription) {}
    }

    func testDeleteByIDDeleteLastClearTrackAndClearAllSupportUndoRedo() throws {
        let state = SongState()
        let a = try XCTUnwrap(state.insert(unit: 0, pattern: 1, startBeat: 0, durationBeats: 4))
        let b = try XCTUnwrap(state.insert(unit: 0, pattern: 2, startBeat: 4, durationBeats: 4))
        let c = try XCTUnwrap(state.insert(unit: 1, pattern: 5, startBeat: 0, durationBeats: 8))

        XCTAssertTrue(state.deleteLast(unit: 0))
        XCTAssertNil(state.block(id: b))
        XCTAssertNotNil(state.block(id: a))
        state.undo()
        XCTAssertNotNil(state.block(id: b))

        XCTAssertTrue(state.clearTrack(unit: 0))
        XCTAssertTrue(state.arrangement.tracks[0].isEmpty)
        XCTAssertNotNil(state.block(id: c))
        state.undo()
        XCTAssertEqual(state.arrangement.tracks[0].count, 2)

        XCTAssertTrue(state.clearAll())
        XCTAssertTrue(state.arrangement.tracks.allSatisfy(\.isEmpty))
        state.undo()
        XCTAssertEqual(state.arrangement.tracks[0].count, 2)
        XCTAssertEqual(state.arrangement.tracks[1].count, 1)
    }

    func testActiveDrumEditorUnitTogglingAndSourceRequest() {
        let state = SongState()
        XCTAssertEqual(state.activeDrumEditorUnit, 2)
        state.activeDrumEditorUnit = nil
        XCTAssertNil(state.activeDrumEditorUnit)
        state.requestSourceEditor(unit: 3)
        XCTAssertEqual(state.activeDrumEditorUnit, 3)
        XCTAssertEqual(state.sourceEditorRequest?.unit, 3)

        state.requestSourceEditor(unit: 2)
        XCTAssertEqual(state.activeDrumEditorUnit, 2)
        XCTAssertEqual(state.sourceEditorRequest?.unit, 2)

        // Synth unit requests shouldn't change activeDrumEditorUnit
        state.requestSourceEditor(unit: 0)
        XCTAssertEqual(state.activeDrumEditorUnit, 2)
        XCTAssertEqual(state.sourceEditorRequest?.unit, 0)
    }

}
