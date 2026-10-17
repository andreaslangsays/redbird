import AppKit
import SwiftUI

enum RackWindowSizing {
    static func contentSize(rack: CGSize, preferredWidth: CGFloat, available: CGSize) -> CGSize {
        let scale = min(preferredWidth / rack.width, available.width / rack.width, available.height / rack.height)
        return CGSize(width: rack.width * scale, height: rack.height * scale)
    }
}

struct RackWindowHost: NSViewRepresentable {
    let rackSize: CGSize
    let zoomMode: String
    @Binding var isFullScreen: Bool

    func makeNSView(context: Context) -> RackWindowView { RackWindowView() }

    func updateNSView(_ view: RackWindowView, context: Context) {
        view.configure(rackSize: rackSize, zoomMode: zoomMode) { fullScreen in
            DispatchQueue.main.async { isFullScreen = fullScreen }
        }
    }

    static func dismantleNSView(_ view: RackWindowView, coordinator: ()) { view.attach(to: nil) }
}

@MainActor final class RackWindowView: NSView {
    private var rackSize = CGSize(width: 1476, height: 1066)
    private var zoomMode = "fit"
    private var fullScreenChanged: (Bool) -> Void = { _ in }
    private weak var attachedWindow: NSWindow?
    private var observers: [NSObjectProtocol] = []
    private var fullScreen = false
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

    func attach(to window: NSWindow?) {
        guard attachedWindow !== window else { return }
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        attachedWindow = window
        guard let window else { return }
        fullScreen = window.styleMask.contains(.fullScreen)
        fullScreenChanged(fullScreen)
        observe(NSWindow.willEnterFullScreenNotification, window: window) { view in
            guard let window = view.attachedWindow else { return }
            view.windowedWidth = window.contentRect(forFrameRect: window.frame).width
            view.fullScreen = true
            view.fullScreenEntryPending = true
            window.contentAspectRatio = .zero
            view.fullScreenChanged(true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak view] in view?.restoreAfterFailedFullScreenEntry() }
        }
        observe(NSWindow.didEnterFullScreenNotification, window: window) { view in
            view.fullScreenEntryPending = false
        }
        observe(NSWindow.didExitFullScreenNotification, window: window) { view in
            view.fullScreenEntryPending = false
            view.fullScreen = false
            view.fitWindow(preferredWidth: view.windowedWidth)
            view.fullScreenChanged(false)
        }
        observe(NSWindow.didChangeScreenNotification, window: window) { view in view.fitWindow() }
        if !fullScreen {
            window.styleMask.remove(.fullSizeContentView)
            window.backgroundColor = NSColor(calibratedRed: 0.13, green: 0.15, blue: 0.16, alpha: 1)
            fitWindow(preferredWidth: windowedWidth)
        }
    }

    func restoreAfterFailedFullScreenEntry() {
        guard fullScreenEntryPending, let window = attachedWindow, !window.styleMask.contains(.fullScreen) else { return }
        fullScreenEntryPending = false
        fullScreen = false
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
        guard let window = attachedWindow, !fullScreen, let screen = window.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let chrome = window.frameRect(forContentRect: .zero).size
        let available = CGSize(width: visible.width - chrome.width, height: visible.height - chrome.height)
        let current = window.contentRect(forFrameRect: window.frame).size
        let desiredWidth = preferredWidth ?? (useZoom ? Double(zoomMode).map { rackSize.width * CGFloat($0) } ?? available.width : current.width)
        let size = RackWindowSizing.contentSize(rack: rackSize, preferredWidth: desiredWidth, available: available)
        window.contentMinSize = RackWindowSizing.contentSize(rack: rackSize, preferredWidth: 820, available: available)
        window.contentAspectRatio = rackSize
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin.x = min(max(visible.minX, window.frame.midX - frame.width / 2), visible.maxX - frame.width)
        frame.origin.y = min(max(visible.minY, window.frame.maxY - frame.height), visible.maxY - frame.height)
        window.setFrame(frame, display: true)
    }
}
