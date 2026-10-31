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
    private var menuBlockID: UInt32?
    private var menuUnit: Int?
    private var menuBeat: Double?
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
        if event.modifierFlags.contains(.control) {
            rightMouseDown(with: event)
            return
        }
        pendingClick?.cancel(); pendingClick = nil
        closeChooser()
        window?.makeFirstResponder(self)
        guard let layout else { return }
        let point = convert(event.locationInWindow, from: nil)
        if event.modifierFlags.contains(.option), case let .block(id, _) = layout.hit(at: point) {
            interaction?.cancel()
            _ = interaction?.state.delete(id: id)
            updateHover(event)
            return
        }
        interaction?.begin(at: point, layout: layout, clickCount: event.clickCount)
    }
    override func rightMouseDown(with event: NSEvent) {
        pendingClick?.cancel(); pendingClick = nil
        closeChooser()
        interaction?.cancel()
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        if let menu = contextMenu(at: point) {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }
    }
    func contextMenu(at point: CGPoint) -> NSMenu? {
        guard let layout, let interaction, let hit = layout.hit(at: point) else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        switch hit {
        case let .block(id, _):
            guard let source = interaction.state.block(id: id) else { return nil }
            interaction.state.select(id: id)
            menuBlockID = id
            menuUnit = source.unit
            let length = layout.length(unit: source.unit, pattern: source.block.pattern)
            let reps = max(1, Int((source.block.durationBeats / length).rounded(.down)))

            let changeItem = NSMenuItem(title: "Pattern wechseln …", action: #selector(menuChangePattern(_:)), keyEquivalent: "")
            changeItem.target = self
            menu.addItem(changeItem)

            let openItem = NSMenuItem(title: "Quelle öffnen", action: #selector(menuOpenSource(_:)), keyEquivalent: "")
            openItem.target = self
            menu.addItem(openItem)

            let dupItem = NSMenuItem(title: "Duplizieren", action: #selector(menuDuplicateBlock(_:)), keyEquivalent: "")
            dupItem.target = self
            menu.addItem(dupItem)

            let plusItem = NSMenuItem(title: "Wiederholung +1", action: #selector(menuRepeatPlus(_:)), keyEquivalent: "")
            plusItem.target = self
            menu.addItem(plusItem)

            if reps > 1 {
                let minusItem = NSMenuItem(title: "Wiederholung -1", action: #selector(menuRepeatMinus(_:)), keyEquivalent: "")
                minusItem.target = self
                menu.addItem(minusItem)
            }

            menu.addItem(.separator())

            let deleteItem = NSMenuItem(title: "Block entfernen", action: #selector(menuDeleteBlock(_:)), keyEquivalent: "\u{08}")
            deleteItem.keyEquivalentModifierMask = []
            deleteItem.target = self
            menu.addItem(deleteItem)

            let clearItem = NSMenuItem(title: "Spur leeren", action: #selector(menuClearTrack(_:)), keyEquivalent: "")
            clearItem.target = self
            menu.addItem(clearItem)
        case let .empty(unit, beat):
            menuBlockID = nil
            menuUnit = unit
            menuBeat = beat
            let pattern = layout.patterns.indices.contains(unit) ? layout.patterns[unit] : 0
            let insertItem = NSMenuItem(title: "Block hier einsetzen (\(songPatternName(pattern)))", action: #selector(menuInsertBlock(_:)), keyEquivalent: "")
            insertItem.target = self
            menu.addItem(insertItem)

            if interaction.state.arrangement.tracks.indices.contains(unit), !interaction.state.arrangement.tracks[unit].isEmpty {
                menu.addItem(.separator())
                let clearItem = NSMenuItem(title: "Spur leeren", action: #selector(menuClearTrack(_:)), keyEquivalent: "")
                clearItem.target = self
                menu.addItem(clearItem)
            }
        }
        return menu
    }
    @objc private func menuChangePattern(_ sender: Any?) {
        guard let id = menuBlockID, let interaction, let source = interaction.state.block(id: id) else { return }
        let expected = Source(unit: source.unit, block: source.block, generation: interaction.state.documentGeneration)
        showChooser(id: id, expected: expected)
    }
    @objc private func menuOpenSource(_ sender: Any?) {
        guard let id = menuBlockID else { return }
        interaction?.onOpenSource?(id)
    }
    @objc private func menuDuplicateBlock(_ sender: Any?) {
        guard let id = menuBlockID else { return }
        _ = interaction?.state.duplicate(id: id)
    }
    @objc private func menuRepeatPlus(_ sender: Any?) {
        guard let id = menuBlockID, let interaction, let layout, let source = interaction.state.block(id: id) else { return }
        let length = layout.length(unit: source.unit, pattern: source.block.pattern)
        let reps = max(1, Int((source.block.durationBeats / length).rounded(.down))) + 1
        _ = interaction.state.repeatBlock(id: id, patternLength: length, count: reps)
    }
    @objc private func menuRepeatMinus(_ sender: Any?) {
        guard let id = menuBlockID, let interaction, let layout, let source = interaction.state.block(id: id) else { return }
        let length = layout.length(unit: source.unit, pattern: source.block.pattern)
        let reps = max(1, Int((source.block.durationBeats / length).rounded(.down)) - 1)
        _ = interaction.state.repeatBlock(id: id, patternLength: length, count: reps)
    }
    @objc private func menuDeleteBlock(_ sender: Any?) {
        guard let id = menuBlockID else { return }
        closeChooser()
        _ = interaction?.state.delete(id: id)
    }
    @objc private func menuClearTrack(_ sender: Any?) {
        guard let unit = menuUnit else { return }
        closeChooser()
        _ = interaction?.state.clearTrack(unit: unit)
    }
    @objc private func menuInsertBlock(_ sender: Any?) {
        guard let unit = menuUnit, let beat = menuBeat, let layout, let interaction,
              layout.patterns.indices.contains(unit) else { return }
        let pattern = layout.patterns[unit]
        _ = interaction.state.insert(unit: unit, pattern: pattern, startBeat: beat, durationBeats: layout.length(unit: unit, pattern: pattern))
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
        let modifiers = event.modifierFlags.intersection([.command, .shift, .control, .option])
        if (event.keyCode == 51 || event.keyCode == 117) && (modifiers.isEmpty || modifiers == .command) {
            closeChooser()
            if interaction?.state.deleteSelected() == true { return }
        }
        if (modifiers == .command || modifiers == [.command, .shift]),
           event.charactersIgnoringModifiers?.lowercased() == "z" {
            closeChooser()
            if modifiers.contains(.shift) { interaction?.state.redo() } else { interaction?.state.undo() }
            return
        }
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
        popover.contentViewController = NSHostingController(rootView: SongPatternChooser(
            pattern: source.block.pattern,
            choose: { [weak self] pattern in
                guard let self else { return }
                if interaction.state.documentGeneration == expected.generation,
                   interaction.state.block(id: id)?.block == source.block, interaction.state.block(id: id)?.unit == source.unit {
                    interaction.state.setPattern(id: id, pattern: pattern)
                }
                self.closeChooser()
            },
            onDelete: { [weak self] in
                guard let self else { return }
                if interaction.state.documentGeneration == expected.generation,
                   interaction.state.block(id: id)?.block == source.block, interaction.state.block(id: id)?.unit == source.unit {
                    _ = interaction.state.delete(id: id)
                }
                self.closeChooser()
            },
            onDuplicate: { [weak self] in
                guard let self else { return }
                if interaction.state.documentGeneration == expected.generation,
                   interaction.state.block(id: id)?.block == source.block, interaction.state.block(id: id)?.unit == source.unit {
                    _ = interaction.state.duplicate(id: id)
                }
                self.closeChooser()
            },
            onOpenSource: { [weak self] in
                guard let self else { return }
                if interaction.state.documentGeneration == expected.generation,
                   interaction.state.block(id: id)?.block == source.block, interaction.state.block(id: id)?.unit == source.unit {
                    interaction.onOpenSource?(id)
                }
                self.closeChooser()
            }
        ))
        popoverSource = expected; patternPopover = popover
        popover.show(relativeTo: anchor, of: self, preferredEdge: .maxY)
    }
}

@MainActor struct SongPatternChooser: View {
    let pattern: Int
    let choose: (Int) -> Void
    var onDelete: (() -> Void)? = nil
    var onDuplicate: (() -> Void)? = nil
    var onOpenSource: (() -> Void)? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Pattern wechseln · \(songPatternName(pattern))").font(.system(size: 12, weight: .bold))
                Spacer(minLength: 8)
                if let onDelete {
                    Button(action: onDelete) {
                        HStack(spacing: 4) {
                            Image(systemName: "trash")
                            Text("Entfernen")
                        }
                    }
                    .buttonStyle(RackButtonStyle(selected: true, tint: RackDesign.red, compact: true, height: 24))
                    .accessibilityLabel("Block entfernen")
                }
            }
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
            if onDuplicate != nil || onOpenSource != nil {
                HStack(spacing: 6) {
                    if let onDuplicate {
                        Button("Duplizieren", action: onDuplicate)
                            .buttonStyle(RackButtonStyle(compact: true, height: 24))
                    }
                    if let onOpenSource {
                        Button("Quelle öffnen", action: onOpenSource)
                            .buttonStyle(RackButtonStyle(compact: true, height: 24))
                    }
                    Spacer(minLength: 0)
                }
            }
        }.padding(12).background(RackDesign.graphite)
    }
}

extension SongPatternTint {
    var color: Color { Color(hue: hue, saturation: saturation, brightness: brightness) }
}
