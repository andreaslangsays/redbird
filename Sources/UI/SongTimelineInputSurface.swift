import AppKit
import RedbirdCore
import SwiftUI

@MainActor struct SongTimelineInputSurface: NSViewRepresentable {
    let interaction: SongTimelineInteraction
    let layout: SongTimelineLayout
    func makeNSView(context: Context) -> SongTimelineInputView { SongTimelineInputView(frame: .zero) }
    func updateNSView(_ view: SongTimelineInputView, context: Context) { view.configure(interaction: interaction, layout: layout) }
    static func dismantleNSView(_ view: SongTimelineInputView, coordinator: ()) { view.stop() }
}

/// A fixed document-space surface: scrolling, block offsets and resize previews
/// cannot feed transformed coordinates back into the current mouse gesture.
@MainActor final class SongTimelineInputView: NSView {
    private var interaction: SongTimelineInteraction?
    private var layout: SongTimelineLayout?
    private var hoverArea: NSTrackingArea?
    private var pendingClick: DispatchWorkItem?
    private var focusObservers: [NSObjectProtocol] = []
    private(set) var patternPopover: NSPopover?
    private struct Source {
        let unit: Int
        let block: SongBlock
        let generation: UInt64
    }
    private var popoverSource: Source?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override init(frame: NSRect) { super.init(frame: frame); setAccessibilityElement(false) }
    required init?(coder: NSCoder) { nil }
    func configure(interaction: SongTimelineInteraction, layout: SongTimelineLayout) {
        self.interaction = interaction; self.layout = layout
        interaction.onEditPattern = { [weak self] id in self?.scheduleChooser(id: id) }
        if let source = popoverSource,
           interaction.state.documentGeneration != source.generation || interaction.state.block(id: source.block.id)?.block != source.block || interaction.state.block(id: source.block.id)?.unit != source.unit { closeChooser() }
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        focusObservers.forEach { NotificationCenter.default.removeObserver($0) }
        focusObservers.removeAll()
        if let window {
            for (name, object) in [(NSWindow.didResignKeyNotification, window as AnyObject), (NSApplication.didResignActiveNotification, NSApplication.shared as AnyObject)] {
                focusObservers.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.cancelPendingClick(); self?.interaction?.cancel() }
                })
            }
        } else { cancelPendingClick(); closeChooser(); interaction?.cancel() }
    }
    private func cancelPendingClick() { pendingClick?.cancel(); pendingClick = nil }
    func stop() {
        cancelPendingClick()
        focusObservers.forEach { NotificationCenter.default.removeObserver($0) }; focusObservers.removeAll()
        closeChooser(); interaction?.cancel(); interaction?.onEditPattern = nil
        NSCursor.arrow.set()
    }
    override func mouseDown(with event: NSEvent) {
        pendingClick?.cancel(); pendingClick = nil
        closeChooser()
        window?.makeFirstResponder(self)
        guard let layout else { return }
        interaction?.begin(at: convert(event.locationInWindow, from: nil), layout: layout, clickCount: event.clickCount)
    }
    override func mouseDragged(with event: NSEvent) {
        interaction?.drag(to: convert(event.locationInWindow, from: nil))
        (interaction?.resizing == true ? NSCursor.resizeLeftRight : NSCursor.closedHand).set()
    }
    override func mouseUp(with event: NSEvent) {
        interaction?.end(at: convert(event.locationInWindow, from: nil))
        updateHover(event)
    }
    override func resignFirstResponder() -> Bool { cancelPendingClick(); interaction?.cancel(); return super.resignFirstResponder() }
    override func scrollWheel(with event: NSEvent) { cancelPendingClick(); interaction?.cancel(); super.scrollWheel(with: event) }
    override func cancelOperation(_ sender: Any?) { cancelPendingClick(); closeChooser(); interaction?.cancel() }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { cancelOperation(nil); return }
        super.keyDown(with: event)
    }
    override func updateTrackingAreas() {
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area); hoverArea = area
        super.updateTrackingAreas()
    }
    private func updateHover(_ event: NSEvent) {
        guard let layout, let interaction else { return }
        interaction.hover(at: convert(event.locationInWindow, from: nil), layout: layout)
        switch interaction.hovered {
        case .block(_, true): NSCursor.resizeLeftRight.set()
        case .block: NSCursor.openHand.set()
        case .empty: NSCursor.crosshair.set()
        case nil: NSCursor.arrow.set()
        }
    }
    override func mouseMoved(with event: NSEvent) { updateHover(event) }
    override func mouseEntered(with event: NSEvent) { updateHover(event) }
    override func mouseExited(with event: NSEvent) {
        if let layout { interaction?.hover(at: nil, layout: layout) }
        NSCursor.arrow.set()
    }
    private func scheduleChooser(id: UInt32) {
        // Wait out the OS double-click interval so the popover cannot swallow
        // the second click intended to open the source editor.
        pendingClick?.cancel()
        guard let interaction, let source = interaction.state.block(id: id) else { return }
        interaction.cancel()
        interaction.state.select(id: id)
        window?.makeFirstResponder(self)
        let expected = Source(unit: source.unit, block: source.block, generation: interaction.state.documentGeneration)
        let work = DispatchWorkItem { [weak self] in self?.showChooser(id: id, expected: expected) }
        pendingClick = work
        DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval, execute: work)
    }
    private func closeChooser() { patternPopover?.close(); patternPopover = nil; popoverSource = nil }
    private func showChooser(id: UInt32, expected: Source) {
        guard let interaction, let layout, !interaction.tracking, window?.isVisible == true, window?.firstResponder === self,
              let source = interaction.state.block(id: id), source.block == expected.block, source.unit == expected.unit,
              interaction.state.documentGeneration == expected.generation,
              interaction.state.selectedBlockID == id else { return }
        let anchor = layout.rect(source.block, unit: source.unit).intersection(visibleRect)
        guard !anchor.isEmpty else { return }
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = false
        popover.contentViewController = NSHostingController(rootView: SongPatternChooser(pattern: source.block.pattern) { [weak self] pattern in
            guard let self else { return }
            if interaction.state.documentGeneration == expected.generation,
               interaction.state.block(id: id)?.block == source.block, interaction.state.block(id: id)?.unit == source.unit {
                interaction.state.setPattern(id: id, pattern: pattern)
            }
            self.closeChooser()
        })
        popoverSource = expected; patternPopover = popover
        popover.show(relativeTo: anchor, of: self, preferredEdge: .maxY)
    }
}

@MainActor struct SongPatternChooser: View {
    let pattern: Int
    let choose: (Int) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Pattern wechseln · \(songPatternName(pattern))").font(.system(size: 12, weight: .bold))
            ForEach(0..<4, id: \.self) { bank in
                HStack(spacing: 4) {
                    ForEach(0..<8, id: \.self) { slot in
                        let value = bank * 8 + slot
                        Button { choose(value) } label: {
                            Text(songPatternName(value)).font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .frame(width: 29, height: 26).foregroundStyle(Color.black)
                                .background(SongPatternTint(slot: value).color)
                                .clipShape(RoundedRectangle(cornerRadius: 3))
                                .overlay(RoundedRectangle(cornerRadius: 3).stroke(value == pattern ? Color.white : .clear, lineWidth: 2))
                        }.buttonStyle(.plain).accessibilityLabel("Pattern \(songPatternName(value))")
                            .accessibilityAddTraits(value == pattern ? .isSelected : [])
                    }
                }
            }
        }.padding(12).background(RackDesign.graphite)
    }
}

extension SongPatternTint {
    var color: Color { Color(hue: hue, saturation: saturation, brightness: brightness) }
}
