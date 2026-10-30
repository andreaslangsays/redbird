import AppKit
import SwiftUI
import XCTest
import RedbirdCore
@testable import Redbird

@MainActor final class SongNavigationTests: XCTestCase {
    func testSourceRequestExpandsSynthTwoAndScrollsOuterRackToSource() throws {
        let defaults = UserDefaults.standard
        let keys = ["rackReferenceZoomMode", "rackSongExpanded", "rackMixerExpanded", "rackSynth2EditorHeight"]
        let saved = keys.map { defaults.object(forKey: $0) }
        defaults.set("1", forKey: keys[0])
        defaults.set(true, forKey: keys[1])
        defaults.set(false, forKey: keys[2])
        defaults.set(250, forKey: keys[3])
        defer {
            for (index, key) in keys.enumerated() {
                if let value = saved[index] { defaults.set(value, forKey: key) }
                else { defaults.removeObject(forKey: key) }
            }
        }
        let unit = try RackAudioUnit(componentDescription: RackAudioUnit.componentDescription)
        let engine = AudioEngine(startDevice: false, startPolling: false, audioUnit: unit)
        defer { engine.shutdown() }
        let view = NSHostingView(rootView: AudioUnitRackView(engine: engine, unit: unit))
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 1476, height: 600),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        func settle() {
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            view.layoutSubtreeIfNeeded()
            if let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) { view.cacheDisplay(in: view.bounds, to: bitmap) }
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            view.layoutSubtreeIfNeeded()
        }
        func scrollViews(_ root: NSView) -> [NSScrollView] {
            ((root as? NSScrollView).map { [$0] } ?? []) + root.subviews.flatMap(scrollViews)
        }
        settle()
        let scroll = try XCTUnwrap(scrollViews(view).first { $0.hasVerticalScroller && $0.contentView.bounds.height > 500 })
        let document = try XCTUnwrap(scroll.documentView)
        let collapsedHeight = document.bounds.height
        engine.openSongPattern(unit: 1, pattern: 20)
        settle()
        XCTAssertEqual(engine.synth2State.activePatternIndex, 20)
        XCTAssertGreaterThan(document.bounds.height, collapsedHeight + 200, "Opening a source must reveal its collapsed piano editor")
        XCTAssertGreaterThan(scroll.contentView.bounds.minY, 600, "The requested source must be brought into the outer rack viewport")
        scroll.contentView.scroll(to: .zero)
        scroll.reflectScrolledClipView(scroll.contentView)
        engine.openSongPattern(unit: 1, pattern: 20)
        settle()
        XCTAssertGreaterThan(scroll.contentView.bounds.minY, 600, "Repeated requests must navigate again")
        engine.openSongPattern(unit: 3, pattern: 29)
        settle()
        XCTAssertEqual(engine.tr909State.activePatternIndex, 29)
        XCTAssertGreaterThan(scroll.contentView.bounds.minY, 1000, "A drum source must open and reveal its grid below the rack panels")
    }
}
