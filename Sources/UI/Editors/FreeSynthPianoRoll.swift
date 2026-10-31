import SwiftUI
import Combine
import AppKit
import RedbirdCore

@MainActor final class FreePlaybackObserver: ObservableObject {
    private(set) var beatPosition: Double = 0
    private(set) var pattern = 0
    private(set) var isPlaying = false
    private var subscription: AnyCancellable?

    init(_ playback: PlaybackIndicator) {
        beatPosition = playback.beatPosition
        pattern = playback.pattern
        isPlaying = playback.isPlaying
        subscription = playback.$beatPosition.combineLatest(playback.$pattern, playback.$isPlaying)
            .sink { [weak self] beat, pat, playing in
                guard let self else { return }
                guard self.beatPosition != beat || self.pattern != pat || self.isPlaying != playing else { return }
                self.objectWillChange.send()
                self.beatPosition = beat
                self.pattern = pat
                self.isPlaying = playing
            }
    }
}

@MainActor private final class FreeEditorStateObserver: ObservableObject {
    private var subscriptions = Set<AnyCancellable>()
    init(_ publishers: [AnyPublisher<Void, Never>]) {
        for p in publishers {
            p.sink { [weak self] in self?.objectWillChange.send() }.store(in: &subscriptions)
        }
    }
}

private func discreteChanges<P: Publisher>(_ publisher: P) -> AnyPublisher<Void, Never> where P.Output: Equatable, P.Failure == Never {
    publisher.removeDuplicates().dropFirst().map { _ in () }.eraseToAnyPublisher()
}

@MainActor private struct FreeEditorPlayhead: View {
    @StateObject private var playback: FreePlaybackObserver
    let selected: Int
    let columnWidth: CGFloat
    let stepBeats: Double
    let height: CGFloat
    let originX: CGFloat

    init(playback: PlaybackIndicator, selected: Int, columnWidth: CGFloat, stepBeats: Double, height: CGFloat, originX: CGFloat = 0) {
        _playback = StateObject(wrappedValue: FreePlaybackObserver(playback))
        self.selected = selected
        self.columnWidth = columnWidth
        self.stepBeats = stepBeats
        self.height = height
        self.originX = originX
    }

    var body: some View {
        if playback.isPlaying && playback.pattern == selected {
            let x = FreeSynthRollInteraction.xPosition(forBeat: playback.beatPosition, columnWidth: columnWidth, stepBeats: stepBeats)
            Rectangle()
                .fill(Color.orange)
                .frame(width: 2, height: height)
                .offset(x: x - originX)
                .accessibilityLabel("Freier Editor-Playhead Beat \(String(format: "%.2f", playback.beatPosition))")
        }
    }
}

private func freeNoteLabel(_ midi: Int) -> String {
    ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"][midi % 12] + "\(midi / 12 - 1)"
}

private func freeBlackKey(_ midi: Int) -> Bool {
    [1, 3, 6, 8, 10].contains(midi % 12)
}

@MainActor struct SynthPatternEditorHost: View {
    let engine: AudioEngine
    let state: TB303State
    let playback: PlaybackIndicator
    let columnWidth: CGFloat
    let editorHeight: CGFloat
    let onClose: (() -> Void)?
    @StateObject private var quantization: SynthQuantizationActions
    @StateObject private var observer: FreeEditorStateObserver

    init(engine: AudioEngine, state: TB303State, playback: PlaybackIndicator, columnWidth: CGFloat = 62, editorHeight: CGFloat = RackDesignLayout.pianoHeight, onClose: (() -> Void)? = nil) {
        _quantization = StateObject(wrappedValue: SynthQuantizationActions(state: state))
        self.engine = engine
        self.state = state
        self.playback = playback
        self.columnWidth = columnWidth
        self.editorHeight = editorHeight
        self.onClose = onClose
        _observer = StateObject(wrappedValue: FreeEditorStateObserver([
            discreteChanges(engine.$soundEngineBackend),
            discreteChanges(engine.clock.$bpm),
            discreteChanges(engine.$isRecording),
            discreteChanges(engine.$recordingError),
            discreteChanges(state.$engineKind),
            discreteChanges(state.$patterns),
            discreteChanges(state.$selectedBank),
            discreteChanges(state.$selectedPatternInBank)
        ]))
    }

    var body: some View {
        let _ = observer
        Group {
        if state.editingEngineKind == .tb303 && state.currentPattern.mode == .pattern && state.currentPattern.freeNotes == nil {
            PianoRollEditor(
                state: state,
                playback: playback,
                audition: { engine.previewNote(unit: state.unitId, midiNote: $0) },
                columnWidth: columnWidth,
                bpm: engine.clock.bpm,
                editorHeight: editorHeight,
                onClose: onClose,
                quantization: quantization
            )
        } else {
            FreeSynthPianoRoll(
                state: state,
                playback: playback,
                audition: { engine.previewNote(unit: state.unitId, midiNote: $0) },
                columnWidth: columnWidth,
                supportsFreeNotes: engine.soundEngineBackend.supportsFreeSynthNotes,
                bpm: engine.clock.bpm,
                isRecording: engine.isRecording,
                editorHeight: editorHeight,
                onClose: onClose,
                quantization: quantization
            )
        }
        }
        .overlay(alignment: .bottomLeading) {
            if let error = engine.recordingError {
                Text(error).font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.black).padding(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange).accessibilityLabel(error)
            }
        }
    }
}

@MainActor struct FreeSynthPianoRoll: View {
    let state: TB303State
    let playback: PlaybackIndicator
    let audition: (Int) -> Void
    let columnWidth: CGFloat
    let supportsFreeNotes: Bool
    let bpm: Double
    let isRecording: Bool
    let editorHeight: CGFloat
    let onClose: (() -> Void)?

    @StateObject private var quantization: SynthQuantizationActions
    @StateObject private var observer: FreeEditorStateObserver
    @State private var zoom: CGFloat = 1
    @State private var editor = FreeSynthRollEditorState()
    @State private var followsRecording = true
    @State private var followPlayhead = true
    @State private var lastFollowPage: Int = -1
    @State private var followTrigger: Int = 0
    @State private var horizontalOffset: CGFloat = 0
    @State private var noteIndex = FreeSynthRollNoteIndex(notes: [])
    @State private var noteHeight: CGFloat = 10

    private let totalRows = 128

    init(
        state: TB303State,
        playback: PlaybackIndicator,
        audition: @escaping (Int) -> Void,
        columnWidth: CGFloat = 62,
        supportsFreeNotes: Bool = true,
        bpm: Double = 120,
        isRecording: Bool = false,
        editorHeight: CGFloat = RackDesignLayout.pianoHeight,
        onClose: (() -> Void)? = nil,
        quantization: SynthQuantizationActions? = nil
    ) {
        _quantization = StateObject(wrappedValue: quantization ?? SynthQuantizationActions(state: state))
        self.state = state
        self.playback = playback
        self.audition = audition
        self.columnWidth = columnWidth
        self.supportsFreeNotes = supportsFreeNotes
        self.bpm = bpm
        self.isRecording = isRecording
        self.editorHeight = editorHeight
        self.onClose = onClose
        _observer = StateObject(wrappedValue: FreeEditorStateObserver([
            discreteChanges(state.$patterns),
            discreteChanges(state.$selectedBank),
            discreteChanges(state.$selectedPatternInBank),
            discreteChanges(state.$engineKind),
            discreteChanges(state.$snap)
        ]))
    }

    private var pageCount: Int { max(1, (state.displayedStepCount + 15) / 16) }
    private var col: CGFloat { columnWidth * zoom }
    private var stepBeats: Double { FreeSynthRollInteraction.stepBeats(for: state.currentPattern) }
    private var canvasHeight: CGFloat { CGFloat(totalRows) * noteHeight }
    private var gridViewportHeight: CGFloat { max(100, editorHeight - 114) }

    /// Displays existing free notes, or a non-mutating preview of legacy steps without materializing `freeNotes`.
    private var displayedNotes: [SynthNoteEvent] {
        FreeSynthPatternEditing.audibleNotes(state.currentPattern)
    }

    private var selectedNote: SynthNoteEvent? {
        guard let id = editor.selectedNoteID else { return nil }
        return displayedNotes.first(where: { $0.id == id })
    }

    private var statusMessage: String? {
        FreeSynthRollInteraction.statusMessage(
            for: state.currentPattern,
            editingEngine: state.editingEngineKind,
            supportsFreeNotes: supportsFreeNotes
        )
    }

    var body: some View {
        let _ = observer
        VStack(spacing: 2) {
            toolbar
            ScrollViewReader { vertical in
                ScrollView(.vertical) {
                    HStack(alignment: .top, spacing: 0) {
                        keyboardColumn.padding(.top, 16)
                        ScrollViewReader { horizontal in
                            ScrollView(.horizontal) {
                                LazyHStack(alignment: .top, spacing: 0) {
                                    ForEach(0..<pageCount, id: \.self) { page in
                                        let steps = FreeSynthRollInteraction.visibleStepRange(offset: CGFloat(page * 16) * col, width: col * 16, columnWidth: col, totalSteps: state.displayedStepCount)
                                        VStack(spacing: 2) {
                                            Color.clear.frame(height: 14)
                                            ZStack(alignment: .topLeading) {
                                                rollCanvas(steps: steps)
                                                FreeEditorPlayhead(playback: playback, selected: state.activePatternIndex, columnWidth: col, stepBeats: stepBeats, height: canvasHeight, originX: CGFloat(steps.lowerBound) * col)
                                                    .allowsHitTesting(false)
                                            }
                                            .frame(width: col * CGFloat(steps.count), height: canvasHeight)
                                            .clipped()
                                        }.id(page)
                                    }
                                }
                                .background(PianoRollScrollObserver(onScroll: {
                                    followPlayhead = false
                                    followsRecording = false
                                    editor.cancelGesture(untilRelease: false)
                                }, onOffset: { offset in
                                    DispatchQueue.main.async {
                                        horizontalOffset = offset
                                    }
                                }, onViewportChange: { editor.cancelGesture(untilRelease: false) }))
                            }
                            .simultaneousGesture(DragGesture(minimumDistance: 3).onChanged { _ in followPlayhead = false; followsRecording = false })
                            .onReceive(playback.$beatPosition) { beat in
                                guard followPlayhead, playback.pattern == state.activePatternIndex, state.currentPattern.mode == .free else { return }
                                if isRecording {
                                    guard followsRecording else { return }
                                } else {
                                    guard playback.isPlaying else { return }
                                }
                                let page = min(pageCount - 1, max(0, Int(beat / max(0.01, stepBeats)) / 16))
                                if lastFollowPage != page {
                                    lastFollowPage = page
                                    editor.cancelGesture(untilRelease: false)
                                    horizontal.scrollTo(page, anchor: .trailing)
                                }
                            }
                            .onChange(of: followTrigger) { _ in
                                guard followPlayhead else { return }
                                let page = min(pageCount - 1, max(0, Int(playback.beatPosition / max(0.01, stepBeats)) / 16))
                                lastFollowPage = page
                                editor.cancelGesture(untilRelease: false)
                                horizontal.scrollTo(page, anchor: .trailing)
                            }
                            .onChange(of: isRecording) { recording in
                                if recording { followsRecording = true; followPlayhead = true }
                            }
                        }
                    }
                }
                .overlay(alignment: .topLeading) { timelineRuler }
                .frame(height: gridViewportHeight)
                .onAppear { vertical.scrollTo(48, anchor: .center) }
            }
            flagRow("ACCENT", isSlide: false)
            flagRow("SLIDE", isSlide: true)
            footerBar
        }
        .onAppear { refreshNoteIndex() }
        .onReceive(state.$patterns) { patterns in
            if patterns.indices.contains(state.activePatternIndex) { noteIndex = FreeSynthRollNoteIndex(notes: FreeSynthPatternEditing.audibleNotes(patterns[state.activePatternIndex])) }
        }
        .onReceive(state.$selectedBank) { bank in
            refreshNoteIndex(slot: bank * 8 + state.selectedPatternInBank)
        }
        .onReceive(state.$selectedPatternInBank) { pattern in
            refreshNoteIndex(slot: state.selectedBank * 8 + pattern)
        }
        .onChange(of: state.activePatternIndex) { _ in editor.resetForPatternChange() }
        .onChange(of: zoom) { _ in editor.cancelGesture(untilRelease: false) }
        .onChange(of: noteHeight) { _ in editor.cancelGesture(untilRelease: false) }
        .onChange(of: state.snap) { _ in editor.cancelGesture(untilRelease: false) }
        .padding(.vertical, 3)
        .frame(height: editorHeight)
        .background(Color(white: 0.08))
        .foregroundColor(.white)
        .help("Leer: Klick setzt, Ziehen zeichnet die Länge · Note: Ziehen verschiebt · Rechter Rand: Länge · ⌥-Ziehen: Anschlagstärke · ⌘⌫: Auswahl löschen · Esc: Zeichnen abbrechen")
    }

    private var timelineRuler: some View {
        HStack(spacing: 0) {
            Text("Note").font(.system(size: 8)).frame(width: 62)
            Canvas { context, size in
                let visible = FreeSynthRollInteraction.visibleStepRange(offset: horizontalOffset, width: size.width, columnWidth: col, totalSteps: state.displayedStepCount)
                for step in visible {
                    let label = step % 16 == 0 ? "\(step + 1)–\(min(step + 16, state.displayedStepCount))" : "\(step + 1)"
                    context.draw(Text(label).font(.system(size: 8, weight: step % 16 == 0 ? .bold : .regular)).foregroundColor(step % 16 == 0 ? .orange : .white), at: CGPoint(x: CGFloat(step) * col - horizontalOffset + col / 2, y: 8))
                }
            }
        }
        .frame(height: 16).background(RackDesign.graphite).allowsHitTesting(false)
    }

    private var toolbar: some View {
        VStack(spacing: 0) {
            toolbarNavigation.frame(height: 28)
            toolbarNoteTools.frame(height: 28)
        }
        .buttonStyle(RackButtonStyle(compact: true))
        .font(.system(size: 11))
        .padding(.horizontal, 10)
        .background(RackDesign.graphite)
    }

    private var toolbarNavigation: some View {
        let bankChar = String(Character(UnicodeScalar(65 + state.selectedBank)!))
        return HStack(spacing: 6) {
            Text("\(state.currentPattern.mode == .free ? "FREE ROLL" : "POLY ROLL") · \(bankChar)\(state.selectedPatternInBank + 1) · \(state.editingEngineKind.title.uppercased())")
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .frame(maxWidth: 220, alignment: .leading)
                .layoutPriority(-1)
            Spacer(minLength: 0)
            Button {
                followPlayhead.toggle()
                followsRecording = followPlayhead
                if followPlayhead { followTrigger &+= 1 }
            } label: {
                Label("Follow", systemImage: "arrow.right.to.line")
            }
            .buttonStyle(RackButtonStyle(selected: followPlayhead, tint: RackDesign.amber, compact: true))
            .help("Playhead bei Wiedergabe automatisch folgen (pausiert bei manuellem Scrollen)")
            RackPopupMenu(
                "Tasten \(Int(noteHeight)) pt",
                width: 110,
                items: [
                    RackPopupItem("Tasten: Klein (8 pt · Mehr Oktaven)") { noteHeight = 8 },
                    RackPopupItem("Tasten: Normal (10 pt)") { noteHeight = 10 },
                    RackPopupItem("Tasten: Groß (12 pt)") { noteHeight = 12 }
                ]
            )
            .help("Tastenhöhe und sichtbare Oktavenanzahl anpassen")
            SynthPatternLengthControls(state: state, bpm: bpm)
            RackPopupMenu("Zoom \(String(format: "%g", Double(zoom)))×", width: 105, items: [CGFloat(1), 1.5, 2].map { level in
                RackPopupItem("\(Int(level * 100)) %") { zoom = level }
            })
            .accessibilityLabel("Piano Roll Zoom")
            .accessibilityValue("\(Int(zoom * 100)) Prozent")
            Button("Kopieren") { PatternClipboard.shared.copy(state.currentPattern) }
            Button("Einfügen") {
                if let p = PatternClipboard.shared.copiedTB303 {
                    editor.resetForPatternChange()
                    state.currentPattern = p
                }
            }
            .disabled(PatternClipboard.shared.copiedTB303 == nil)
            if let onClose {
                Button(action: onClose) { Image(systemName: "chevron.up") }
                    .accessibilityLabel("Piano Roll schließen")
            }
        }
    }

    private var toolbarNoteTools: some View {
        HStack(spacing: 6) {
            PatternShiftControls { steps in
                let success = state.shiftCurrentPattern(steps: steps)
                if success { editor.resetForPatternChange() }
                return success
            }
            RackPopupMenu("Länge: \(String(format: "%g", editor.insertionDurationBeats)) B", width: 120, items: FreeSynthNoteLength.allCases.map { length in
                RackPopupItem(length.rawValue) { editor.noteLength = length }
            })
            .accessibilityLabel("Notenlänge neuer Noten; übernimmt zuletzt bearbeitete Länge")
            .accessibilityValue("\(editor.insertionDurationBeats) Beats")
            RackPopupMenu("Snap: \(state.snap.title)", width: 105, items: SynthSnap.allCases.map { snap in
                RackPopupItem(snap.title) { state.snap = snap }
            })
            .accessibilityLabel("Snap Synth \(state.unitId)")
            .accessibilityValue(state.snap.title)
            Text(selectedNote == nil ? "Anschlag neu" : "Anschlag Auswahl")
                .font(.system(size: 10)).fixedSize()
            TextField("Velocity", value: velocityBinding, format: .number.grouping(.never))
                .textFieldStyle(.roundedBorder).frame(width: 38)
                .accessibilityLabel(selectedNote == nil ? "Velocity neuer Noten, 1 bis 127" : "Velocity der Auswahl, 1 bis 127")
            Slider(value: Binding(get: { Double(velocityBinding.wrappedValue) }, set: { velocityBinding.wrappedValue = Int($0.rounded()) }), in: 1...127, step: 1)
                .frame(minWidth: 60, idealWidth: 110, maxWidth: 140)
                .accessibilityLabel(selectedNote == nil ? "Velocity neuer Noten" : "Velocity der Auswahl")
            Spacer(minLength: 0)
            SynthQuantizationControls(state: state, actions: quantization, selectedNoteID: selectedNote?.id)
            Button("Accent") {
                if let id = selectedNote?.id { _ = state.toggleFreeNoteAccent(id: id) }
            }
            .buttonStyle(RackButtonStyle(selected: selectedNote?.isAccent == true, compact: true))
            .disabled(selectedNote == nil)
            Button("Slide") {
                if let id = selectedNote?.id { _ = state.toggleFreeNoteSlide(id: id) }
            }
            .buttonStyle(RackButtonStyle(selected: selectedNote?.isSlide == true, compact: true))
            .disabled(selectedNote == nil)
            Text("⌘⌫ Löschen")
                .font(.system(size: 10)).foregroundStyle(.secondary)
                .help("Ausgewählte Note nur in der fokussierten Pianoroll löschen")
        }
    }

    private var velocityBinding: Binding<Int> {
        Binding(get: {
            if let selectedNote { return max(1, min(127, Int((selectedNote.velocity * 127).rounded()))) }
            return editor.insertionVelocityMIDI
        }, set: { value in
            let note = selectedNote
            apply(editor.setVelocityMIDI(value, selectedNote: note))
        })
    }

    private func apply(_ edit: FreeSynthRollEditorState.Edit?) {
        guard let edit else { return }
        switch edit {
        case .insert(let midi, let beat, let duration, let velocity):
            if let note = state.insertFreeNote(midiNote: midi, startBeat: beat, durationBeats: duration, velocity: velocity) {
                editor.selectedNoteID = note.id
                editor.remember(note)
                audition(Int(note.midiNote))
            }
        case .move(let id, let start, let midi, let duration):
            let previousPitch = selectedNote?.midiNote
            if let note = state.moveFreeNote(id: id, startBeat: start, midiNote: midi, baseDurationBeats: duration) {
                editor.remember(note)
                if note.midiNote != previousPitch { audition(Int(note.midiNote)) }
            }
        case .resize(let id, let duration):
            if let note = state.resizeFreeNote(id: id, durationBeats: duration) { editor.remember(note) }
        case .delete(let id):
            if state.deleteFreeNote(id: id), editor.selectedNoteID == id { editor.selectedNoteID = nil }
        case .velocity(let id, let value): _ = state.setFreeNoteVelocity(id: id, velocity: value)
        }
    }

    private var keyboardColumn: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
                .frame(width: 1, height: noteHeight)
                .offset(y: CGFloat(127 - 48) * noteHeight)
                .id(48)
            Canvas { context, size in
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.8)))
                var dividers = Path()
                for row in 0..<totalRows {
                    let midi = 127 - row
                    let y = CGFloat(row) * noteHeight
                    if freeBlackKey(midi) {
                        context.fill(Path(CGRect(x: 0, y: y, width: 38, height: noteHeight)), with: .color(Color(white: 0.08)))
                    }
                    dividers.move(to: CGPoint(x: 0, y: y + noteHeight))
                    dividers.addLine(to: CGPoint(x: size.width, y: y + noteHeight))
                    if midi % 12 == 0 {
                        context.draw(
                            Text(freeNoteLabel(midi)).font(.system(size: 8)).foregroundColor(Color(white: 0.3)),
                            at: CGPoint(x: size.width - 12, y: y + noteHeight * 0.5)
                        )
                    }
                }
                context.stroke(dividers, with: .color(Color.black.opacity(0.3)), lineWidth: 0.5)
            }
            .frame(width: 62, height: canvasHeight)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onEnded { value in
                        let row = Int(value.location.y / max(1, noteHeight))
                        let midi = max(0, min(127, 127 - row))
                        audition(midi)
                    }
            )
            .accessibilityLabel("Klaviatur C-1 bis G9 vorhören")
        }
        .frame(width: 62, height: canvasHeight)
    }

    private var footerBar: some View {
        let notes = displayedNotes
        let modeText = state.currentPattern.freeNotes == nil ? "Step-Vorschau (erster Edit aktiviert freie Noten)" : "Freie Noten: \(notes.count)/\(FreeSynthPatternEditing.capacity)"
        return HStack(spacing: 12) {
            Text(statusMessage ?? modeText)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(statusMessage == nil ? Color(white: 0.72) : Color.orange)
                .lineLimit(1)
                .help(statusMessage ?? modeText)
            if let sel = selectedNote {
                Text("Auswahl: \(freeNoteLabel(Int(sel.midiNote))) · Start \(String(format: "%.3f", sel.startBeat)) B · Dauer \(String(format: "%.3f", sel.durationBeats)) B\(sel.isAccent ? " · Accent" : "")\(sel.isSlide ? " · Slide" : "")")
                    .font(.system(size: 9))
                    .foregroundColor(.orange)
            }
            Spacer()
            Text("\(state.editingEngineKind == .tb303 ? "Monophon" : "5 Stimmen Polyphonie") · Snap \(state.snap.title)")
                .font(.system(size: 9))
                .foregroundColor(Color(white: 0.6))
        }
        .padding(.horizontal, 10)
        .frame(height: 16)
    }

    private func refreshNoteIndex(slot: Int? = nil) {
        let index = slot ?? state.activePatternIndex
        guard state.patterns.indices.contains(index) else { return }
        noteIndex = FreeSynthRollNoteIndex(notes: FreeSynthPatternEditing.audibleNotes(state.patterns[index]))
    }

    private func rollCanvas(steps: Range<Int>) -> some View {
        let notes = noteIndex.notes(in: steps, stepBeats: stepBeats)
        let currentStepBeats = stepBeats
        let currentSnap = state.snap
        let activeSteps = state.displayedStepCount
        let originX = CGFloat(steps.lowerBound) * col
        let isTriplet = state.currentPattern.isTriplet

        return Canvas { context, size in
            for row in 0..<totalRows {
                let midi = 127 - row
                let y = CGFloat(row) * noteHeight
                let rowRect = CGRect(x: 0, y: y, width: size.width, height: noteHeight)
                context.fill(Path(rowRect), with: .color(freeBlackKey(midi) ? Color(white: 0.115) : Color(white: 0.14)))
                context.stroke(Path(rowRect), with: .color(Color.white.opacity(midi % 12 == 0 ? 0.10 : 0.04)), lineWidth: 0.5)
            }

            if let snapStep = currentSnap.stepBeats(triplet: isTriplet), snapStep > 0 {
                let totalBeats = Double(steps.upperBound) * currentStepBeats
                var beat = Double(steps.lowerBound) * currentStepBeats
                while beat <= totalBeats + 1e-9 {
                    let x = FreeSynthRollInteraction.xPosition(forBeat: beat, columnWidth: col, stepBeats: currentStepBeats) - originX
                    var line = Path()
                    line.move(to: CGPoint(x: x, y: 0))
                    line.addLine(to: CGPoint(x: x, y: size.height))
                    context.stroke(line, with: .color(Color.cyan.opacity(0.12)), lineWidth: 0.5)
                    beat += snapStep
                }
            }

            for i in steps {
                let stepRect = CGRect(x: CGFloat(i - steps.lowerBound) * col, y: 0, width: col, height: size.height)
                context.stroke(Path(stepRect), with: .color(Color.white.opacity(i % 16 == 0 ? 0.6 : i % 4 == 0 ? 0.28 : 0.09)), lineWidth: 0.5)
                if i >= activeSteps {
                    context.fill(Path(stepRect), with: .color(.black.opacity(0.55)))
                }
            }

            let palette: [Color] = [
                Color(red: 0.87, green: 0.36, blue: 0.33),
                Color(red: 0.89, green: 0.63, blue: 0.28),
                Color(red: 0.76, green: 0.72, blue: 0.25),
                Color(red: 0.40, green: 0.74, blue: 0.36),
                Color(red: 0.27, green: 0.72, blue: 0.56),
                Color(red: 0.30, green: 0.64, blue: 0.79),
                Color(red: 0.77, green: 0.38, blue: 0.64)
            ]

            for note in notes {
                let rect = FreeSynthRollInteraction.noteRect(for: note, columnWidth: col, noteHeight: noteHeight, stepBeats: currentStepBeats).offsetBy(dx: -originX, dy: 0)
                let baseColor = palette[Int(note.midiNote) % palette.count]
                let fillColor = note.isAccent ? Color.orange : baseColor
                context.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(fillColor.opacity(0.35 + 0.65 * Double(note.velocity))))
                let isSelected = (note.id == editor.selectedNoteID)
                context.stroke(
                    Path(roundedRect: rect, cornerRadius: 1.5),
                    with: .color(isSelected ? .white : .black.opacity(0.65)),
                    lineWidth: isSelected ? 1.2 : 0.6
                )
                let handleX = max(rect.minX + 2, rect.maxX - 3)
                context.fill(Path(CGRect(x: handleX, y: rect.minY + 1, width: 2, height: max(2, rect.height - 2))), with: .color(.black.opacity(0.55)))
                if note.isSlide && rect.width >= 8 {
                    var slidePath = Path()
                    slidePath.move(to: CGPoint(x: rect.minX + 2, y: rect.maxY - 2))
                    slidePath.addQuadCurve(to: CGPoint(x: rect.maxX - 4, y: rect.minY + 2), control: CGPoint(x: rect.midX, y: rect.maxY - 2))
                    context.stroke(slidePath, with: .color(.white.opacity(0.85)), lineWidth: 1.2)
                }
            }

            if steps.upperBound == activeSteps {
                context.fill(Path(CGRect(x: size.width - 2, y: 0, width: 2, height: size.height)), with: .color(.orange))
            }

            if !supportsFreeNotes {
                context.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: 24)), with: .color(Color.orange.opacity(0.85)))
            }
        }
        .overlay {
            if case let .insert(midi, beat, duration, velocity) = editor.insertionPreview {
                let start = FreeSynthRollInteraction.quantizedBeat(beat, snap: state.snap, triplet: isTriplet)
                let end = state.currentPattern.durationBeats
                let preview = SynthNoteEvent(id: 0, midiNote: midi, startBeat: start, durationBeats: min(duration, max(0, end - start)), velocity: velocity)
                let rect = FreeSynthRollInteraction.noteRect(for: preview, columnWidth: col, noteHeight: noteHeight, stepBeats: stepBeats).offsetBy(dx: -originX, dy: 0)
                if start < end {
                    RoundedRectangle(cornerRadius: 1.5).fill(Color.cyan.opacity(0.55))
                        .overlay(RoundedRectangle(cornerRadius: 1.5).stroke(.white, lineWidth: 1))
                        .frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY)
                }
            }
        }
        .overlay {
            PianoRollInputSurface(onBegin: { point, velocity in
                let absolute = CGPoint(x: point.x + originX, y: point.y)
                let hit = FreeSynthRollInteraction.hitTest(point: absolute, notes: notes, columnWidth: col, noteHeight: noteHeight, stepBeats: stepBeats)
                editor.beginGesture(at: absolute, hit: hit, patternIndex: state.activePatternIndex, adjustingVelocity: velocity)
                apply(editor.updateGesture(at: absolute, patternIndex: state.activePatternIndex, columnWidth: col, noteHeight: noteHeight, stepBeats: stepBeats))
            }, onDrag: { point in
                apply(editor.updateGesture(at: CGPoint(x: point.x + originX, y: point.y), patternIndex: state.activePatternIndex, columnWidth: col, noteHeight: noteHeight, stepBeats: stepBeats))
            }, onEnd: { point in
                apply(editor.endGesture(at: CGPoint(x: point.x + originX, y: point.y), patternIndex: state.activePatternIndex, columnWidth: col, noteHeight: noteHeight, stepBeats: stepBeats, canInsert: !FreeSynthRollInteraction.isAtCapacity(state.currentPattern)))
            }, onCancel: {
                editor.cancelGesture(untilRelease: false)
            }, onDelete: {
                if let id = selectedNote?.id { apply(.delete(id: id)) }
            }, cursor: { point in
                switch FreeSynthRollInteraction.hitTest(point: CGPoint(x: point.x + originX, y: point.y), notes: notes, columnWidth: col, noteHeight: noteHeight, stepBeats: stepBeats) {
                case .none: return .crosshair
                case .body: return .openHand
                case .resize: return .resizeLeftRight
                }
            })
        }
        .accessibilityLabel("Freier Poly-Piano-Roll: 5 Stimmen, Snap \(state.snap.title)")
    }

    private func isStepAccent(_ index: Int) -> Bool {
        if let notes = state.currentPattern.freeNotes {
            let beat = stepBeats
            let start = Double(index) * beat
            let end = start + beat
            if let note = notes.first(where: { $0.startBeat >= start - 1e-4 && $0.startBeat < end - 1e-4 }) {
                return note.isAccent
            }
        }
        guard index < state.currentPattern.steps.count else { return false }
        return state.currentPattern.steps[index].isAccent
    }

    private func isStepSlide(_ index: Int) -> Bool {
        if let notes = state.currentPattern.freeNotes {
            let beat = stepBeats
            let start = Double(index) * beat
            let end = start + beat
            if let note = notes.first(where: { $0.startBeat >= start - 1e-4 && $0.startBeat < end - 1e-4 }) {
                return note.isSlide
            }
        }
        guard index < state.currentPattern.steps.count else { return false }
        return state.currentPattern.steps[index].isSlide
    }

    private func toggleStepAccent(_ index: Int) {
        if var notes = state.currentPattern.freeNotes {
            let beat = stepBeats
            let start = Double(index) * beat
            let end = start + beat
            var modified = false
            for i in notes.indices where notes[i].startBeat >= start - 1e-4 && notes[i].startBeat < end - 1e-4 {
                notes[i].isAccent.toggle()
                modified = true
            }
            if modified {
                var p = state.currentPattern
                p.freeNotes = notes
                state.currentPattern = p
                return
            }
        }
        guard (0..<state.displayedStepCount).contains(index) else { return }
        let current = state.currentPattern.steps[index].isAccent
        state.editPianoStep(index, accent: !current)
    }

    private func toggleStepSlide(_ index: Int) {
        if var notes = state.currentPattern.freeNotes {
            let beat = stepBeats
            let start = Double(index) * beat
            let end = start + beat
            var modified = false
            for i in notes.indices where notes[i].startBeat >= start - 1e-4 && notes[i].startBeat < end - 1e-4 {
                if notes[i].isSlide {
                    notes[i].legatoFromID = nil
                    notes[i].legatoFromPreviousLoop = false
                } else {
                    let prevStart = start - beat
                    if let pred = notes.first(where: { $0.startBeat >= prevStart - 1e-4 && $0.startBeat < start - 1e-4 }) {
                        notes[i].legatoFromID = pred.id
                    } else {
                        notes[i].legatoFromPreviousLoop = true
                    }
                }
                modified = true
            }
            if modified {
                var p = state.currentPattern
                p.freeNotes = notes
                state.currentPattern = p
                return
            }
        }
        guard (0..<state.displayedStepCount).contains(index) else { return }
        let current = state.currentPattern.steps[index].isSlide
        state.editPianoStep(index, slide: !current)
    }

    private func flagRow(_ title: String, isSlide: Bool) -> some View {
        HStack(spacing: 0) {
            Text(title).font(.system(size: 8, weight: .bold, design: .monospaced))
                .foregroundColor(Color(white: 0.6))
                .frame(width: 62, alignment: .trailing)
                .padding(.trailing, 4)
            Canvas { context, size in
                let totalSteps = state.displayedStepCount
                let visible = FreeSynthRollInteraction.visibleStepRange(offset: horizontalOffset, width: size.width, columnWidth: col, totalSteps: totalSteps)
                let boxW = max(10, min(col - 2, 22))
                let boxH: CGFloat = 11
                let activeColor = isSlide ? RackDesign.amber : RackDesign.orange
                let inactiveColor = Color(white: 0.22)
                for step in visible {
                    let active = isSlide ? isStepSlide(step) : isStepAccent(step)
                    let centerX = CGFloat(step) * col - horizontalOffset + col * 0.5
                    let rect = CGRect(x: centerX - boxW * 0.5, y: (size.height - boxH) * 0.5, width: boxW, height: boxH)
                    let path = Path(roundedRect: rect, cornerRadius: 1.5)
                    context.fill(path, with: .color(active ? activeColor : inactiveColor))
                    context.stroke(path, with: .color(Color.black.opacity(0.6)), lineWidth: 0.5)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onEnded { value in
                        let step = Int((value.location.x + horizontalOffset) / max(1, col))
                        guard (0..<state.displayedStepCount).contains(step) else { return }
                        if isSlide {
                            toggleStepSlide(step)
                        } else {
                            toggleStepAccent(step)
                        }
                    }
            )
            .accessibilityLabel("\(title) Steps")
        }
        .frame(height: 14)
        .background(RackDesign.graphite.opacity(0.85))
    }
}
