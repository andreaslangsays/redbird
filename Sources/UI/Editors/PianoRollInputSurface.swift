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
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let token { NotificationCenter.default.removeObserver(token) }
            token = nil
            if let offsetToken { NotificationCenter.default.removeObserver(offsetToken) }
            offsetToken = nil
            guard window != nil else { return }
            offsetToken = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: nil, queue: .main) { [weak self] notification in
                guard let self, let clip = notification.object as? NSClipView,
                      let scroll = clip.superview as? NSScrollView, self.ownsTimeline(scroll) else { return }
                self.onViewportChange?()
                if (scroll.documentView?.frame.width ?? 0) > scroll.contentView.bounds.width + 1 {
                    self.onOffset?(clip.bounds.origin.x)
                }
            }
            token = NotificationCenter.default.addObserver(forName: NSScrollView.willStartLiveScrollNotification, object: nil, queue: .main) { [weak self] notification in
                guard let self, let scroll = notification.object as? NSScrollView, self.ownsTimeline(scroll) else { return }
                self.onScroll?()
            }
        }

        private func ownsTimeline(_ scroll: NSScrollView) -> Bool {
            guard let window, scroll.window === window,
                  ((scroll.documentView?.frame.width ?? 0) > scroll.contentView.bounds.width + 1 ||
                   (scroll.documentView?.frame.height ?? 0) > scroll.contentView.bounds.height + 1) else { return false }
            let timelineFrame = scroll.convert(scroll.bounds, to: nil)
            return convert(visibleRect, to: nil).intersects(timelineFrame)
        }

        nonisolated deinit {
            // NotificationCenter automatically unregisters observers on deallocation in modern macOS,
            // and viewDidMoveToWindow(nil) already cleans up active tokens on the main actor.
        }
    }
}
