import AppKit
import XCTest
@testable import Redbird

@MainActor final class RackWindowSizingTests: XCTestCase {
    private let rack = CGSize(width: 1476, height: 1066)

    func testWindowFitsWidthAndUsesFullAvailableHeightOnDifferentScreens() {
        for available in [CGSize(width: 1440, height: 850), CGSize(width: 2560, height: 1400), CGSize(width: 800, height: 500)] {
            let size = RackWindowSizing.contentSize(rack: rack, preferredWidth: 1380, available: available)
            XCTAssertLessThanOrEqual(size.width, available.width)
            XCTAssertEqual(size.height, available.height)
        }
    }

    func testZoomResizesWidthWithinScreenBoundsWhileMaintainingFullAvailableHeight() {
        let largeScreen = CGSize(width: 4000, height: 3000)
        let zoomed = RackWindowSizing.contentSize(rack: rack, preferredWidth: rack.width * 1.5, available: largeScreen)
        XCTAssertEqual(zoomed.width, 2214, accuracy: 0.001)
        XCTAssertEqual(zoomed.height, 3000, accuracy: 0.001)
        let capped = RackWindowSizing.contentSize(rack: rack, preferredWidth: rack.width * 2, available: CGSize(width: 1440, height: 850))
        XCTAssertEqual(capped.width, 1440, accuracy: 0.001)
        XCTAssertEqual(capped.height, 850, accuracy: 0.001)
    }

    func testExpandedRackUsesFullAvailableHeight() {
        let expanded = CGSize(width: 1476, height: 1250)
        let size = RackWindowSizing.contentSize(rack: expanded, preferredWidth: 1200, available: CGSize(width: 1440, height: 850))
        XCTAssertEqual(size.width, 1200, accuracy: 0.001)
        XCTAssertEqual(size.height, 850, accuracy: 0.001)
    }

    func testNativeWindowReleasesAspectRatioForFreeVerticalResizing() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 700), styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        let controller = RackWindowView()
        controller.configure(rackSize: rack, zoomMode: "fit", fullScreenChanged: { _ in })
        controller.attach(to: window)
        // Aspect ratio must be .zero so window height is not constrained artificially
        XCTAssertEqual(window.contentAspectRatio, .zero)
        XCTAssertFalse(window.styleMask.contains(.fullSizeContentView))
        NotificationCenter.default.post(name: NSWindow.willEnterFullScreenNotification, object: window)
        XCTAssertEqual(window.contentAspectRatio, .zero)
        XCTAssertEqual(window.resizeIncrements, NSSize(width: 1, height: 1))
        NotificationCenter.default.post(name: NSWindow.didEnterFullScreenNotification, object: window)
        NotificationCenter.default.post(name: NSWindow.willExitFullScreenNotification, object: window)
        controller.configure(rackSize: CGSize(width: 1476, height: 1200), zoomMode: "fit", fullScreenChanged: { _ in })
        XCTAssertEqual(window.contentAspectRatio, .zero)
        window.setFrame(NSRect(x: 40, y: 40, width: 1200, height: 800), display: true)
        XCTAssertTrue(window.frame.width.isFinite && window.frame.height.isFinite)
        NotificationCenter.default.post(name: NSWindow.didExitFullScreenNotification, object: window)
        XCTAssertEqual(window.contentAspectRatio, .zero)
        NotificationCenter.default.post(name: NSWindow.willEnterFullScreenNotification, object: window)
        controller.restoreAfterFailedFullScreenEntry()
        XCTAssertEqual(window.contentAspectRatio, .zero)
        controller.attach(to: nil)
    }
}
