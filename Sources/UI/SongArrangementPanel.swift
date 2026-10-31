import AppKit
import Combine
import RedbirdCore
import SwiftUI

@MainActor struct SongModeControl: View {
    let state: SongState
    @State private var mode: SongPlaybackMode
    init(state: SongState) { self.state = state; _mode = State(initialValue: state.arrangement.mode) }
    var body: some View {
        HStack(spacing: 2) {
            Button("PATTERN") { state.setMode(.pattern) }
                .buttonStyle(RackButtonStyle(selected: mode == .pattern, compact: true, height: 22))
            Button("SONG") { state.setMode(.song) }
                .buttonStyle(RackButtonStyle(selected: mode == .song, compact: true, height: 22))
        }
        .accessibilityLabel("Wiedergabemodus")
        .onReceive(state.$arrangement.map(\.mode).removeDuplicates()) { mode = $0 }
    }
}

@MainActor struct SongArrangementPanel: View {
    static let collapsedHeight: CGFloat = 32
    static let expandedHeight: CGFloat = 326
    let engine: AudioEngine
    @State private var expanded: Bool = {
        UserDefaults.standard.object(forKey: "rackSongExpanded") as? Bool ?? true
    }()
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    expanded.toggle()
                    UserDefaults.standard.set(expanded, forKey: "rackSongExpanded")
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        Text("Song Arrangement")
                    }.font(.system(size: 13, weight: .bold, design: .monospaced))
                }.buttonStyle(.plain)
                    .accessibilityValue(expanded ? "aufgeklappt" : "eingeklappt")
                SongModeControl(state: engine.songState)
                Spacer()
                Text("Pattern-Verweise · Klick: Pattern/Aktionen · Doppelklick: Quelle · Rechtsklick/⌥-Klick/⌫: Entfernen")
                    .font(.system(size: 10)).foregroundStyle(Color.gray)
            }.padding(.horizontal, 24).frame(height: Self.collapsedHeight)
            if expanded { SongArrangementEditor(engine: engine).frame(height: Self.expandedHeight - Self.collapsedHeight) }
        }
        .frame(width: RackDesignLayout.width)
        .foregroundStyle(Color(white: 0.86))
        .modifier(RackPanelSurface())
    }
}

@MainActor private struct SongArrangementEditor: View {
    let engine: AudioEngine
    @StateObject private var interaction: SongTimelineInteraction
    @State private var arrangement: SongArrangement
    @State private var selected: UInt32?
    @State private var error: String?
    @State private var patterns = [0, 0, 0, 0]
    @State private var lengths: [[Double]]
    @State private var pointsPerBeat: Double = 32
    @State private var raster: Double = 4
    private let names = ["Synth 1", "Synth 2", "TR-808", "TR-909"]
    private var state: SongState { engine.songState }
    private var timelineWidth: CGFloat { max(1228, CGFloat((arrangement.durationBeats + 8) * pointsPerBeat)) }
    init(engine: AudioEngine) {
        self.engine = engine
        let interaction = SongTimelineInteraction(state: engine.songState)
        interaction.onOpenSource = { [weak engine] id in
            guard let engine, let source = engine.songState.block(id: id) else { return }
            engine.openSongPattern(unit: source.unit, pattern: source.block.pattern)
        }
        _interaction = StateObject(wrappedValue: interaction)
        _arrangement = State(initialValue: engine.songState.arrangement)
        _selected = State(initialValue: engine.songState.selectedBlockID)
        _error = State(initialValue: engine.songState.error)
        _lengths = State(initialValue: [engine.synth1State.patterns.map(\.durationBeats), engine.synth2State.patterns.map(\.durationBeats),
            engine.tr808State.patterns.map { Double($0.stepCount) * ($0.isTriplet ? 1.0 / 6 : 0.25) },
            engine.tr909State.patterns.map { Double($0.stepCount) * ($0.isTriplet ? 1.0 / 6 : 0.25) }])
    }
    var body: some View {
        VStack(spacing: 4) {
            controls
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    Text("QUELLPATTERN").font(.system(size: 9, design: .monospaced)).frame(height: 24)
                    ForEach(0..<4, id: \.self) { unit in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 4) {
                                Text(names[unit]).font(.system(size: 11, weight: .bold, design: .monospaced))
                                Spacer(minLength: 2)
                                Button { add(unit: unit, beat: arrangement.tracks[unit].last?.endBeat ?? 0) } label: {
                                    Image(systemName: "plus")
                                }.buttonStyle(RackButtonStyle(compact: true, height: 20))
                                    .accessibilityLabel("\(names[unit]) Block hinzufügen")
                                    .help("Block am Ende der Spur anfügen")
                                Button { _ = state.deleteLast(unit: unit) } label: {
                                    Image(systemName: "minus")
                                }.buttonStyle(RackButtonStyle(compact: true, height: 20))
                                    .disabled(arrangement.tracks[unit].isEmpty)
                                    .accessibilityLabel("\(names[unit]) letzten Block entfernen")
                                    .help("Letzten Block auf dieser Spur entfernen")
                                Button { _ = state.clearTrack(unit: unit) } label: {
                                    Image(systemName: "trash")
                                }.buttonStyle(RackButtonStyle(compact: true, height: 20))
                                    .disabled(arrangement.tracks[unit].isEmpty)
                                    .accessibilityLabel("\(names[unit]) Spur leeren")
                                    .help("Alle Blöcke auf dieser Spur entfernen")
                            }
                            RackPopupMenu(
                                songPatternName(patterns[unit]),
                                width: 144,
                                items: (0..<32).map { slot in
                                    RackPopupItem(songPatternName(slot), id: "src_\(unit)_\(slot)") {
                                        patterns[unit] = slot
                                    }
                                }
                            )
                            .accessibilityLabel("\(names[unit]) Quellpattern")
                        }.padding(.horizontal, 8).frame(width: 160, height: 52)
                    }
                }.background(RackDesign.graphite)
                ScrollView(.horizontal) {
                    ZStack(alignment: .topLeading) {
                        VStack(spacing: 0) {
                            SongRuler(width: timelineWidth, pointsPerBeat: pointsPerBeat)
                            ForEach(0..<4, id: \.self) { unit in
                                lane(unit: unit)
                            }
                        }
                        SongPlayhead(state: state, pointsPerBeat: pointsPerBeat)
                        SongTimelineInputSurface(interaction: interaction, layout: layout)
                            .frame(width: timelineWidth, height: 208).offset(y: 24)
                    }.frame(width: timelineWidth, height: 232, alignment: .topLeading)
                }.frame(height: 234)
            }
            inspector
        }
        .padding(.horizontal, 24).padding(.bottom, 6)
        .background(SongEditorKeyboardSurface(state: state))
        .onReceive(state.$arrangement) { arrangement = $0; interaction.reconcile($0) }
        .transaction { $0.animation = nil }
        .onReceive(state.$selectedBlockID) { selected = $0 }
        .onReceive(state.$error) { error = $0 }
        .onChange(of: pointsPerBeat) { _ in interaction.cancel() }
        .onChange(of: raster) { _ in interaction.cancel() }
        .onDisappear { interaction.cancel() }
        .onReceive(engine.synth1State.$patterns.map { $0.map(\.durationBeats) }.removeDuplicates()) { lengths[0] = $0 }
        .onReceive(engine.synth2State.$patterns.map { $0.map(\.durationBeats) }.removeDuplicates()) { lengths[1] = $0 }
        .onReceive(engine.tr808State.$patterns.map { $0.map { Double($0.stepCount) * ($0.isTriplet ? 1.0 / 6 : 0.25) } }.removeDuplicates()) { lengths[2] = $0 }
        .onReceive(engine.tr909State.$patterns.map { $0.map { Double($0.stepCount) * ($0.isTriplet ? 1.0 / 6 : 0.25) } }.removeDuplicates()) { lengths[3] = $0 }
    }
    private var controls: some View {
        HStack(spacing: 10) {
            Button("Aus aktuellen Patterns starten") {
                state.seed(patterns: [engine.synth1State.activePatternIndex, engine.synth2State.activePatternIndex,
                                      engine.tr808State.activePatternIndex, engine.tr909State.activePatternIndex],
                           lengths: [engine.synth1State.currentPattern.durationBeats, engine.synth2State.currentPattern.durationBeats,
                                     Double(engine.tr808State.currentPattern.stepCount) * (engine.tr808State.currentPattern.isTriplet ? 1.0 / 6 : 0.25),
                                     Double(engine.tr909State.currentPattern.stepCount) * (engine.tr909State.currentPattern.isTriplet ? 1.0 / 6 : 0.25)])
            }.buttonStyle(RackButtonStyle(compact: true, height: 22))
            Button("Song leeren") { _ = state.clearAll() }
                .disabled(arrangement.tracks.allSatisfy(\.isEmpty))
                .accessibilityLabel("Song leeren")
            Toggle("Song loopen", isOn: Binding(get: { arrangement.loop }, set: { state.setLoop($0) }))
                .toggleStyle(.checkbox).font(.system(size: 10))
            Button("Undo") { state.undo() }.disabled(!state.canUndo)
            Button("Redo") { state.redo() }.disabled(!state.canRedo)
            Spacer()
            Text("Raster").font(.system(size: 10))
            RackPopupMenu(
                raster == 4.0 ? "Takt" : raster == 1.0 ? "Beat" : raster == 0.25 ? "1/16" : "Triole",
                width: 82,
                items: [
                    RackPopupItem("Takt", id: "r_4") { raster = 4.0 },
                    RackPopupItem("Beat", id: "r_1") { raster = 1.0 },
                    RackPopupItem("1/16", id: "r_025") { raster = 0.25 },
                    RackPopupItem("Triole", id: "r_tri") { raster = 1.0 / 6 }
                ]
            )
            .accessibilityLabel("Raster")
            Text("Zoom").font(.system(size: 10))
            Slider(value: $pointsPerBeat, in: 12...96).frame(width: 105)
        }.frame(height: 24).buttonStyle(RackButtonStyle(compact: true, height: 22))
    }
    private var layout: SongTimelineLayout {
        SongTimelineLayout(arrangement: arrangement, pointsPerBeat: pointsPerBeat, raster: raster, patterns: patterns, lengths: lengths)
    }
    private func lane(unit: Int) -> some View {
        ZStack(alignment: .leading) {
            SongLaneGrid(pointsPerBeat: pointsPerBeat)
            ForEach(arrangement.tracks[unit]) { block in
                let preview = interaction.preview.flatMap { $0.unit == unit && $0.block.id == block.id ? $0 : nil }
                let presented = preview?.block ?? block
                SongBlockView(block: presented, selected: selected == block.id,
                              hovered: isHovered(block.id), valid: preview?.valid ?? true,
                              patternLength: patternLength(unit: unit, slot: block.pattern), pointsPerBeat: pointsPerBeat)
                    .accessibilityAction(named: "Pattern wechseln") { interaction.onEditPattern?(block.id) }
                    .accessibilityAction(named: "Quelle öffnen") { engine.openSongPattern(unit: unit, pattern: block.pattern) }
                    .accessibilityAction(named: "Block entfernen") { _ = state.delete(id: block.id) }
            }
            if let preview = interaction.preview, preview.unit == unit, preview.inserting {
                SongBlockView(block: preview.block, selected: true, hovered: false, valid: preview.valid,
                              patternLength: patternLength(unit: unit, slot: preview.block.pattern), pointsPerBeat: pointsPerBeat)
                    .opacity(0.85)
            } else if interaction.preview == nil, case let .empty(track, beat) = interaction.hovered, track == unit {
                let block = SongBlock(id: 0, pattern: patterns[unit], startBeat: beat,
                                      durationBeats: patternLength(unit: unit, slot: patterns[unit]))
                SongBlockView(block: block, selected: false, hovered: true, valid: layout.accepts(block, unit: unit),
                              patternLength: block.durationBeats, pointsPerBeat: pointsPerBeat)
                    .opacity(0.42).accessibilityHidden(true)
            }
        }.frame(width: timelineWidth, height: 52).allowsHitTesting(false)
    }
    private func isHovered(_ id: UInt32) -> Bool {
        if case let .block(hoveredID, _) = interaction.hovered { return hoveredID == id }
        return false
    }
    @ViewBuilder private var inspector: some View {
        HStack(spacing: 10) {
            if let selected, let source = state.block(id: selected) {
                let length = patternLength(unit: source.unit, slot: source.block.pattern)
                let reps = max(1, Int((source.block.durationBeats / length).rounded(.down)))
                Text("\(names[source.unit]) · \(songPatternName(source.block.pattern))")
                RackPopupMenu(
                    songPatternName(source.block.pattern),
                    width: 72,
                    items: (0..<32).map { slot in
                        RackPopupItem(songPatternName(slot), id: "insp_\(slot)") {
                            state.setPattern(id: selected, pattern: slot)
                        }
                    }
                )
                .accessibilityLabel("Pattern")
                Text("Start \(source.block.startBeat, specifier: "%.2f") · Länge \(source.block.durationBeats, specifier: "%.2f") Beats")
                Button("Duplizieren") { state.duplicate(id: selected) }
                Button("Wiederholung -1") {
                    state.repeatBlock(id: selected, patternLength: length, count: max(1, reps - 1))
                }.disabled(reps <= 1)
                Button("Wiederholung +1") {
                    state.repeatBlock(id: selected, patternLength: length, count: reps + 1)
                }
                Button("Quelle öffnen") { engine.openSongPattern(unit: source.unit, pattern: source.block.pattern) }
                Button { _ = state.delete(id: selected) } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "trash")
                        Text("Entfernen")
                    }
                }
                .buttonStyle(RackButtonStyle(selected: true, tint: RackDesign.red, compact: true, height: 22))
                .accessibilityLabel("Block entfernen")
                if let error {
                    Text(error).foregroundStyle(RackDesign.red).lineLimit(1)
                }
            } else {
                Text(error ?? "Leere Spur anklicken zum Einsetzen · rechte Kante ziehen zum Wiederholen · Rechtsklick, ⌥-Klick oder ⌫ zum Entfernen")
                    .foregroundStyle(error == nil ? Color.gray : RackDesign.red)
                    .lineLimit(1)
            }
            Spacer()
        }.font(.system(size: 10, design: .monospaced)).frame(height: 22)
            .buttonStyle(RackButtonStyle(compact: true, height: 22))
    }
    private func patternLength(unit: Int, slot: Int) -> Double {
        guard lengths.indices.contains(unit), lengths[unit].indices.contains(slot) else { return 4 }
        return max(1.0 / 64, lengths[unit][slot])
    }
    private func add(unit: Int, beat: Double) {
        state.insert(unit: unit, pattern: patterns[unit], startBeat: beat, durationBeats: patternLength(unit: unit, slot: patterns[unit]))
    }
}

func songPatternName(_ slot: Int) -> String { "\(String(UnicodeScalar(65 + slot / 8)!))\(slot % 8 + 1)" }

private struct SongRuler: View {
    let width: CGFloat
    let pointsPerBeat: Double
    var body: some View {
        Canvas { context, size in
            let bars = Int(Double(size.width) / (4 * pointsPerBeat)) + 1
            var ticks = Path()
            for bar in 0..<bars {
                let x = CGFloat(Double(bar * 4) * pointsPerBeat)
                context.draw(Text("\(bar + 1)").font(.system(size: 9, design: .monospaced)).foregroundColor(.gray), at: CGPoint(x: x + 10, y: 9))
                ticks.move(to: CGPoint(x: x, y: 18)); ticks.addLine(to: CGPoint(x: x, y: 24))
            }
            context.stroke(ticks, with: .color(.gray), lineWidth: 1)
        }.frame(width: width, height: 24).background(RackDesign.graphite).accessibilityLabel("Taktlineal in 4/4")
    }
}

@MainActor private struct SongPlayhead: View {
    let state: SongState
    let pointsPerBeat: Double
    @State private var beat: Double = 0
    var body: some View {
        Rectangle().fill(RackDesign.red).frame(width: 1, height: 232)
            .offset(x: CGFloat(max(0, beat.isFinite ? beat : 0) * pointsPerBeat))
            .allowsHitTesting(false).accessibilityHidden(true)
            .onReceive(state.$playheadBeat.removeDuplicates()) { beat = $0 }
    }
}

private struct SongLaneGrid: View {
    let pointsPerBeat: Double
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(RackDesign.darkChassisDeep))
            let beats = Int(Double(size.width) / pointsPerBeat) + 1
            var barLines = Path()
            var beatLines = Path()
            for beat in 0..<beats {
                let x = Double(beat) * pointsPerBeat
                if beat % 4 == 0 {
                    barLines.move(to: CGPoint(x: x, y: 0))
                    barLines.addLine(to: CGPoint(x: x, y: size.height))
                } else {
                    beatLines.move(to: CGPoint(x: x, y: 0))
                    beatLines.addLine(to: CGPoint(x: x, y: size.height))
                }
            }
            context.stroke(beatLines, with: .color(.white.opacity(0.065)), lineWidth: 1)
            context.stroke(barLines, with: .color(.white.opacity(0.21)), lineWidth: 1)
            context.fill(Path(CGRect(x: 0, y: size.height - 1, width: size.width, height: 1)), with: .color(.white.opacity(0.12)))
        }
    }
}

/// Presentation only: pointer handling belongs to the fixed lane input surface.
private struct SongBlockView: View {
    let block: SongBlock
    let selected: Bool
    let hovered: Bool
    let valid: Bool
    let patternLength: Double
    let pointsPerBeat: Double
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(songPatternName(block.pattern)).font(.system(size: 11, weight: .bold, design: .monospaced))
                Text("×\(block.durationBeats / patternLength, specifier: "%.2g")").font(.system(size: 9, design: .monospaced))
            }.padding(.leading, 6).frame(maxWidth: .infinity, alignment: .leading)
            Rectangle().fill(Color.white.opacity(hovered ? 0.7 : 0.3)).frame(width: 7)
        }
        .foregroundStyle(Color.black).frame(width: max(10, CGFloat(block.durationBeats * pointsPerBeat)), height: 42)
        .background(valid ? SongPatternTint(slot: block.pattern).color.opacity(selected || hovered ? 1 : 0.8) : RackDesign.red)
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(selected || hovered ? Color.white : Color.black, lineWidth: selected ? 2 : 1))
        .offset(x: CGFloat(block.startBeat * pointsPerBeat))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Pattern \(songPatternName(block.pattern)), Start \(block.startBeat), Länge \(block.durationBeats) Beats")
    }
}

/// Keyboard shortcuts apply only after a click in this editor and never while a text field owns focus.
@MainActor private struct SongEditorKeyboardSurface: NSViewRepresentable {
    let state: SongState
    func makeNSView(context: Context) -> SongEditorKeyboardView { SongEditorKeyboardView(state: state) }
    func updateNSView(_ view: SongEditorKeyboardView, context: Context) { view.state = state }
    static func dismantleNSView(_ view: SongEditorKeyboardView, coordinator: ()) { view.stop() }
}

@MainActor private final class SongEditorKeyboardView: NSView {
    var state: SongState
    private var monitor: Any?
    private var active = false
    init(state: SongState) { self.state = state; super.init(frame: .zero); install() }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    func stop() { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }
    private func install() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] event in
            guard let self, let window = self.window, let eventWindow = event.window,
                  eventWindow === window || eventWindow.parent === window else { return event }
            if event.type == .leftMouseDown || event.type == .rightMouseDown {
                if eventWindow === window {
                    self.active = self.bounds.contains(self.convert(event.locationInWindow, from: nil))
                }
                return event
            }
            guard self.active, !(eventWindow.firstResponder is NSTextView) else { return event }
            let modifiers = event.modifierFlags.intersection([.command, .shift, .control, .option])
            if (event.keyCode == 51 || event.keyCode == 117) && (modifiers.isEmpty || modifiers == .command) {
                return self.state.deleteSelected() ? nil : event
            }
            guard modifiers == .command || modifiers == [.command, .shift] else { return event }
            if event.charactersIgnoringModifiers?.lowercased() == "z" {
                if event.modifierFlags.contains(.shift) { self.state.redo() } else { self.state.undo() }
                return nil
            }
            return event
        }
    }
}
