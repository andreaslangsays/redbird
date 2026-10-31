import AppKit
import XCTest
@testable import Redbird

@MainActor final class RackWindowSizingTests: XCTestCase {
    private let rack = CGSize(width: 1476, height: 1066)

    func testWindowFitsRackWithoutLetterboxingOnDifferentScreens() {
        for available in [CGSize(width: 1440, height: 850), CGSize(width: 2560, height: 1400), CGSize(width: 800, height: 500)] {
            let size = RackWindowSizing.contentSize(rack: rack, preferredWidth: 1380, available: available)
            XCTAssertEqual(size.width / size.height, rack.width / rack.height, accuracy: 0.0001)
            XCTAssertLessThanOrEqual(size.width, available.width)
            XCTAssertLessThanOrEqual(size.height, available.height)
        }
    }

    func testZoomResizesRackAndWindowTogetherWithinScreenBounds() {
        let largeScreen = CGSize(width: 4000, height: 3000)
        let zoomed = RackWindowSizing.contentSize(rack: rack, preferredWidth: rack.width * 1.5, available: largeScreen)
        XCTAssertEqual(zoomed.width, 2214, accuracy: 0.001)
        XCTAssertEqual(zoomed.height, 1599, accuracy: 0.001)
        let capped = RackWindowSizing.contentSize(rack: rack, preferredWidth: rack.width * 2, available: CGSize(width: 1440, height: 850))
        XCTAssertEqual(capped.height, 850, accuracy: 0.001)
    }

    func testExpandedRackKeepsItsNewAspectRatio() {
        let expanded = CGSize(width: 1476, height: 1250)
        let size = RackWindowSizing.contentSize(rack: expanded, preferredWidth: 1200, available: CGSize(width: 1440, height: 850))
        XCTAssertEqual(size.width / size.height, expanded.width / expanded.height, accuracy: 0.0001)
        XCTAssertEqual(size.height, 850, accuracy: 0.001)
    }

    func testNativeWindowLocksAspectRatioButReleasesItForFullScreen() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 700), styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        let controller = RackWindowView()
        controller.configure(rackSize: rack, zoomMode: "fit", fullScreenChanged: { _ in })
        controller.attach(to: window)
        XCTAssertEqual(window.contentAspectRatio, rack)
        XCTAssertFalse(window.styleMask.contains(.fullSizeContentView))
        let size = window.contentRect(forFrameRect: window.frame).size
        XCTAssertEqual(size.width, size.height * rack.width / rack.height, accuracy: 1.5)
        NotificationCenter.default.post(name: NSWindow.willEnterFullScreenNotification, object: window)
        XCTAssertEqual(window.contentAspectRatio, .zero)
        XCTAssertEqual(window.resizeIncrements, NSSize(width: 1, height: 1))
        NotificationCenter.default.post(name: NSWindow.didEnterFullScreenNotification, object: window)
        NotificationCenter.default.post(name: NSWindow.willExitFullScreenNotification, object: window)
        // Reconfiguring while exiting fullscreen must not re-apply aspect ratio mid-transition
        controller.configure(rackSize: CGSize(width: 1476, height: 1200), zoomMode: "fit", fullScreenChanged: { _ in })
        XCTAssertEqual(window.contentAspectRatio, .zero)
        window.setFrame(NSRect(x: 40, y: 40, width: 1200, height: 800), display: true)
        XCTAssertTrue(window.frame.width.isFinite && window.frame.height.isFinite)
        NotificationCenter.default.post(name: NSWindow.didExitFullScreenNotification, object: window)
        XCTAssertEqual(window.contentAspectRatio, CGSize(width: 1476, height: 1200))
        NotificationCenter.default.post(name: NSWindow.willEnterFullScreenNotification, object: window)
        controller.restoreAfterFailedFullScreenEntry()
        XCTAssertEqual(window.contentAspectRatio, CGSize(width: 1476, height: 1200))
        controller.attach(to: nil)
    }
}
