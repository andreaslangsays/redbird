import AppKit
import SwiftUI
import XCTest
import RedbirdCore
@testable import Redbird

@MainActor final class RackScrollingTests: XCTestCase {
    func testExpandedMixerAndInstrumentEditorsShareOneReachableScrollDocument() throws {
        let defaults = UserDefaults.standard
        let oldMixer = defaults.object(forKey: "rackMixerExpanded")
        let oldZoom = defaults.object(forKey: "rackReferenceZoomMode")
        defaults.set(true, forKey: "rackMixerExpanded")
        defaults.set("fit", forKey: "rackReferenceZoomMode")
        defer {
            if let oldMixer { defaults.set(oldMixer, forKey: "rackMixerExpanded") } else { defaults.removeObject(forKey: "rackMixerExpanded") }
            if let oldZoom { defaults.set(oldZoom, forKey: "rackReferenceZoomMode") } else { defaults.removeObject(forKey: "rackReferenceZoomMode") }
        }
        let unit = try RackAudioUnit(componentDescription: RackAudioUnit.componentDescription)
        let engine = AudioEngine(startDevice: false, startPolling: false, audioUnit: unit)
        defer { engine.shutdown() }
        let view = NSHostingView(rootView: AudioUnitRackView(engine: engine, unit: unit))
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 980, height: 600),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        view.layoutSubtreeIfNeeded()
        if let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) { view.cacheDisplay(in: view.bounds, to: bitmap) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        view.layoutSubtreeIfNeeded()
        func scrollViews(_ root: NSView) -> [NSScrollView] {
            ((root as? NSScrollView).map { [$0] } ?? []) + root.subviews.flatMap { scrollViews($0) }
        }
        let allScrolls = scrollViews(view)
        let scrolls = allScrolls.filter { $0.hasVerticalScroller && $0.contentView.bounds.height >= 500 }
        XCTAssertEqual(scrolls.count, 1, "Mixer and editors must share one vertical scroll area")
        let scroll = try XCTUnwrap(scrolls.first)
        let document = try XCTUnwrap(scroll.documentView)
        XCTAssertGreaterThan(document.bounds.height, 1500 * 980 / RackDesignLayout.width,
                             "The scroll document must include the expanded mixer and the full instrument column")
        XCTAssertGreaterThan(document.bounds.height, scroll.contentView.bounds.height + 100)
        let expandedHeight = document.bounds.height
        defaults.set(false, forKey: "rackMixerExpanded")
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        view.layoutSubtreeIfNeeded()
        if let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) { view.cacheDisplay(in: view.bounds, to: bitmap) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        XCTAssertLessThan(document.bounds.height, expandedHeight - 200,
                          "Collapsing the mixer must update the scroll extent")
        defaults.set(true, forKey: "rackMixerExpanded")
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        view.layoutSubtreeIfNeeded()
        if let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) { view.cacheDisplay(in: view.bounds, to: bitmap) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        XCTAssertEqual(document.bounds.height, expandedHeight, accuracy: 2)
        let bottom = max(0, document.bounds.maxY - scroll.contentView.bounds.height)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: bottom))
        scroll.reflectScrolledClipView(scroll.contentView)
        XCTAssertEqual(scroll.contentView.bounds.maxY, document.bounds.maxY, accuracy: 2,
                       "The bottom of the rack must remain reachable with the mixer expanded")
    }
}
