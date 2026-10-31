import AppKit
import SwiftUI

enum RackWindowSizing {
    static func contentSize(rack: CGSize, preferredWidth: CGFloat, available: CGSize) -> CGSize {
        let safeRackW = rack.width.isFinite && rack.width > 1 ? rack.width : 1476
        let safeRackH = rack.height.isFinite && rack.height > 1 ? rack.height : 920
        let safeAvailW = available.width.isFinite && available.width > 1 ? available.width : safeRackW
        let safeAvailH = available.height.isFinite && available.height > 1 ? available.height : safeRackH
        let safePrefW = preferredWidth.isFinite && preferredWidth > 1 ? preferredWidth : safeAvailW
        let scale = max(0.1, min(safePrefW / safeRackW, safeAvailW / safeRackW, safeAvailH / safeRackH))
        return CGSize(width: safeRackW * scale, height: safeRackH * scale)
    }
}

struct RackWindowHost: NSViewRepresentable {
    let rackSize: CGSize
    let zoomMode: String
    @Binding var isFullScreen: Bool

    func makeNSView(context: Context) -> RackWindowView { RackWindowView() }

    func updateNSView(_ view: RackWindowView, context: Context) {
        view.configure(rackSize: rackSize, zoomMode: zoomMode) { fullScreen in
            DispatchQueue.main.async {
                if isFullScreen != fullScreen {
                    isFullScreen = fullScreen
                }
            }
        }
    }

    static func dismantleNSView(_ view: RackWindowView, coordinator: ()) { view.attach(to: nil) }
}

@MainActor final class RackWindowView: NSView {
    private var rackSize = CGSize(width: 1476, height: 920)
    private var zoomMode = "fit"
    private var fullScreenChanged: (Bool) -> Void = { _ in }
    private weak var attachedWindow: NSWindow?
    private var observers: [NSObjectProtocol] = []
    private var fullScreen = false
    private var fullScreenTransitioning = false
    private var fullScreenEntryPending = false
    private var windowedWidth: CGFloat = 1380

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        DispatchQueue.main.async { [weak self] in self?.attach(to: self?.window) }
    }

    func configure(rackSize: CGSize, zoomMode: String, fullScreenChanged: @escaping (Bool) -> Void) {
        let sizeChanged = self.rackSize != rackSize
        let zoomChanged = self.zoomMode != zoomMode
        self.rackSize = rackSize
        self.zoomMode = zoomMode
        self.fullScreenChanged = fullScreenChanged
        if sizeChanged || zoomChanged {
            DispatchQueue.main.async { [weak self] in self?.fitWindow(useZoom: zoomChanged) }
        }
    }

    /// Clears NSWindow's internal aspect-ratio constraint safely without leaving a 0:0 divisor active during AppKit fullscreen transitions.
    private func releaseAspectRatio(for window: NSWindow) {
        window.resizeIncrements = NSSize(width: 1, height: 1)
    }

    func attach(to window: NSWindow?) {
        guard attachedWindow !== window else { return }
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        attachedWindow = window
        guard let window else { return }
        fullScreen = window.styleMask.contains(.fullScreen)
        fullScreenTransitioning = false
        fullScreenChanged(fullScreen)
        observe(NSWindow.willEnterFullScreenNotification, window: window) { view in
            guard let window = view.attachedWindow else { return }
            let currentWidth = window.contentRect(forFrameRect: window.frame).width
            if currentWidth.isFinite && currentWidth >= 400 {
                view.windowedWidth = currentWidth
            }
            view.fullScreen = true
            view.fullScreenTransitioning = true
            view.fullScreenEntryPending = true
            view.releaseAspectRatio(for: window)
            view.fullScreenChanged(true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak view] in view?.restoreAfterFailedFullScreenEntry() }
        }
        observe(NSWindow.didEnterFullScreenNotification, window: window) { view in
            view.fullScreenEntryPending = false
            view.fullScreenTransitioning = false
            view.fullScreen = true
            if let window = view.attachedWindow {
                view.releaseAspectRatio(for: window)
            }
        }
        observe(NSWindow.willExitFullScreenNotification, window: window) { view in
            view.fullScreenEntryPending = false
            view.fullScreenTransitioning = true
            if let window = view.attachedWindow {
                view.releaseAspectRatio(for: window)
            }
        }
        observe(NSWindow.didExitFullScreenNotification, window: window) { view in
            view.fullScreenEntryPending = false
            view.fullScreenTransitioning = false
            view.fullScreen = false
            if let window = view.attachedWindow {
                view.releaseAspectRatio(for: window)
            }
            view.fitWindow(preferredWidth: view.windowedWidth)
            view.fullScreenChanged(false)
        }
        observe(NSWindow.didChangeScreenNotification, window: window) { view in
            guard !view.fullScreen, !view.fullScreenTransitioning else { return }
            view.fitWindow()
        }
        if !fullScreen {
            window.styleMask.remove(.fullSizeContentView)
            window.backgroundColor = NSColor(calibratedRed: 0.13, green: 0.15, blue: 0.16, alpha: 1)
            fitWindow(preferredWidth: windowedWidth)
        }
    }

    func restoreAfterFailedFullScreenEntry() {
        guard fullScreenEntryPending, let window = attachedWindow, !window.styleMask.contains(.fullScreen) else { return }
        fullScreenEntryPending = false
        fullScreenTransitioning = false
        fullScreen = false
        releaseAspectRatio(for: window)
        fitWindow(preferredWidth: windowedWidth)
        fullScreenChanged(false)
    }

    private func observe(_ name: Notification.Name, window: NSWindow, action: @escaping (RackWindowView) -> Void) {
        observers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
            guard let self else { return }
            action(self)
        })
    }

    private func fitWindow(useZoom: Bool = false, preferredWidth: CGFloat? = nil) {
        guard let window = attachedWindow,
              !fullScreen,
              !fullScreenTransitioning,
              !window.styleMask.contains(.fullScreen),
              rackSize.width.isFinite, rackSize.width > 1,
              rackSize.height.isFinite, rackSize.height > 1,
              let screen = window.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        guard visible.width.isFinite, visible.height.isFinite, visible.width > 100, visible.height > 100 else { return }
        let chrome = window.frameRect(forContentRect: .zero).size
        let available = CGSize(
            width: max(320, visible.width - max(0, chrome.width)),
            height: max(240, visible.height - max(0, chrome.height))
        )
        let current = window.contentRect(forFrameRect: window.frame).size
        let fallbackWidth = rackSize.width > 2000
            ? available.width
            : (current.width.isFinite && current.width >= 320 ? min(current.width, windowedWidth) : windowedWidth)
        let desiredWidth = preferredWidth ?? (useZoom ? Double(zoomMode).map { rackSize.width * CGFloat($0) } ?? available.width : fallbackWidth)
        let size = RackWindowSizing.contentSize(rack: rackSize, preferredWidth: desiredWidth, available: available)
        let minSize = RackWindowSizing.contentSize(rack: rackSize, preferredWidth: 760, available: available)
        guard size.width.isFinite, size.height.isFinite, size.width >= 200, size.height >= 150 else { return }
        releaseAspectRatio(for: window)
        window.contentMinSize = minSize
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        let currentMidX = window.frame.midX.isFinite ? window.frame.midX : visible.midX
        let currentMaxY = window.frame.maxY.isFinite ? window.frame.maxY : visible.maxY
        frame.origin.x = min(max(visible.minX, currentMidX - frame.width / 2), max(visible.minX, visible.maxX - frame.width))
        frame.origin.y = min(max(visible.minY, currentMaxY - frame.height), max(visible.minY, visible.maxY - frame.height))
        if frame.origin.x.isFinite && frame.origin.y.isFinite && frame.width.isFinite && frame.height.isFinite {
            if abs(window.frame.origin.x - frame.origin.x) > 0.5 ||
               abs(window.frame.origin.y - frame.origin.y) > 0.5 ||
               abs(window.frame.width - frame.width) > 0.5 ||
               abs(window.frame.height - frame.height) > 0.5 {
                window.setFrame(frame, display: false)
            }
        }
        window.contentAspectRatio = rackSize
    }
}
