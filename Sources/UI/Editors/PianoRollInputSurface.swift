import AppKit
import SwiftUI

enum PianoRollDeleteShortcut {
    static func matches(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, isRepeat: Bool) -> Bool {
        keyCode == 51 && modifiers.intersection([.command, .option, .shift, .control]) == .command && !isRepeat
    }
}

/// Each canvas owns its responder. Shortcuts cannot leak into another roll or a text field.
@MainActor struct PianoRollInputSurface: NSViewRepresentable {
    var onBegin: (CGPoint, Bool) -> Void
    var onDrag: (CGPoint) -> Void
    var onEnd: (CGPoint) -> Void
    var onCancel: () -> Void
    var onDelete: () -> Void
    var cursor: (CGPoint) -> NSCursor = { _ in .crosshair }

    func makeNSView(context: Context) -> PianoRollInputView { PianoRollInputView() }
    func updateNSView(_ view: PianoRollInputView, context: Context) {
        view.onBegin = onBegin; view.onDrag = onDrag; view.onEnd = onEnd
        view.onCancel = onCancel; view.onDelete = onDelete; view.cursor = cursor
    }
}

@MainActor final class PianoRollInputView: NSView {
    var onBegin: ((CGPoint, Bool) -> Void)?
    var onDrag: ((CGPoint) -> Void)?
    var onEnd: ((CGPoint) -> Void)?
    var onCancel: (() -> Void)?
    var onDelete: (() -> Void)?
    var cursor: ((CGPoint) -> NSCursor)?
    private var tracking = false
    private var hoverArea: NSTrackingArea?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override init(frame: NSRect) { super.init(frame: frame); setAccessibilityElement(false) }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        tracking = true
        onBegin?(convert(event.locationInWindow, from: nil), event.modifierFlags.contains(.option))
    }
    override func mouseDragged(with event: NSEvent) {
        if tracking { onDrag?(convert(event.locationInWindow, from: nil)) }
    }
    override func mouseUp(with event: NSEvent) {
        guard tracking else { return }
        tracking = false
        onEnd?(convert(event.locationInWindow, from: nil))
    }
    private func cancelTracking() {
        tracking = false
        onCancel?()
    }
    override func resignFirstResponder() -> Bool { cancelTracking(); return super.resignFirstResponder() }
    override func scrollWheel(with event: NSEvent) { cancelTracking(); super.scrollWheel(with: event) }
    override func cancelOperation(_ sender: Any?) { cancelTracking() }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { cancelTracking(); return }
        if handleDelete(event) { return }
        super.keyDown(with: event)
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        handleDelete(event) || super.performKeyEquivalent(with: event)
    }
    private func handleDelete(_ event: NSEvent) -> Bool {
        guard window?.firstResponder === self,
              PianoRollDeleteShortcut.matches(keyCode: event.keyCode, modifiers: event.modifierFlags, isRepeat: event.isARepeat) else { return false }
        // No deletion during a drag, including the selection underlying a preview.
        if !tracking { onDelete?() }
        return true
    }
    override func updateTrackingAreas() {
        if hoverArea == nil {
            let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
            addTrackingArea(area)
            hoverArea = area
        }
        super.updateTrackingAreas()
    }
    override func mouseMoved(with event: NSEvent) { cursor?(convert(event.locationInWindow, from: nil)).set() }
    override func mouseExited(with event: NSEvent) { NSCursor.arrow.set() }
}

/// AppKit reports live wheel/trackpad scrolling separately from programmatic scrollTo.
@MainActor struct PianoRollScrollObserver: NSViewRepresentable {
    let onScroll: () -> Void
    let onOffset: (CGFloat) -> Void
    let onViewportChange: () -> Void
    func makeNSView(context: Context) -> ScrollObservationView {
        let view = ScrollObservationView()
        view.onScroll = onScroll
        view.onOffset = onOffset
        view.onViewportChange = onViewportChange
        return view
    }
    func updateNSView(_ view: ScrollObservationView, context: Context) { view.onScroll = onScroll; view.onOffset = onOffset; view.onViewportChange = onViewportChange }

    final class ScrollObservationView: NSView {
        var onScroll: (() -> Void)?
        var onOffset: ((CGFloat) -> Void)?
        var onViewportChange: (() -> Void)?
        private var offsetToken: NSObjectProtocol?
        private var token: NSObjectProtocol?
        private var lastOriginX: CGFloat = .nan
        private var lastSize: CGSize = .zero
        private var pendingUpdate = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            teardownObservers()
            guard window != nil else { return }
            DispatchQueue.main.async { [weak self] in
                self?.attachToEnclosingScrollView()
            }
        }

        private func teardownObservers() {
            if let token { NotificationCenter.default.removeObserver(token) }
            token = nil
            if let offsetToken { NotificationCenter.default.removeObserver(offsetToken) }
            offsetToken = nil
        }

        private func findTimelineScrollView() -> NSScrollView? {
            var current: NSView? = self
            while let view = current {
                if let scroll = view as? NSScrollView, scroll.hasHorizontalScroller {
                    return scroll
                }
                current = view.superview
            }
            return enclosingScrollView
        }

        private func attachToEnclosingScrollView() {
            teardownObservers()
            guard window != nil, let scroll = findTimelineScrollView() else { return }
            let clip = scroll.contentView
            clip.postsBoundsChangedNotifications = true
            lastOriginX = clip.bounds.origin.x
            lastSize = clip.bounds.size

            offsetToken = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: .main) { [weak self, weak scroll] _ in
                guard let self, let scroll else { return }
                let bounds = scroll.contentView.bounds
                let originChanged = abs(bounds.origin.x - self.lastOriginX) > 0.5
                let sizeChanged = abs(bounds.width - self.lastSize.width) > 0.5 || abs(bounds.height - self.lastSize.height) > 0.5
                guard originChanged || sizeChanged else { return }
                self.lastOriginX = bounds.origin.x
                self.lastSize = bounds.size
                let hasHorizScroll = (scroll.documentView?.frame.width ?? 0) > bounds.width + 1
                let newX = bounds.origin.x
                guard !self.pendingUpdate else { return }
                self.pendingUpdate = true
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.pendingUpdate = false
                    self.onViewportChange?()
                    if hasHorizScroll {
                        self.onOffset?(newX)
                    }
                }
            }
            token = NotificationCenter.default.addObserver(forName: NSScrollView.willStartLiveScrollNotification, object: scroll, queue: .main) { [weak self] _ in
                guard let self else { return }
                DispatchQueue.main.async { [weak self] in
                    self?.onScroll?()
                }
            }
        }

        nonisolated deinit {
            // NotificationCenter automatically unregisters observers on deallocation in modern macOS,
            // and viewDidMoveToWindow(nil) already cleans up active tokens on the main actor.
        }
    }
}
