import AppKit
import RedbirdCore
import SwiftUI

/// Large central DAW Piano Roll for Synth tracks in Studio Mode.
/// Supports Free MIDI Regions (polyphonic, arbitrary length, live recorded takes)
/// and automatically converts/edits Synth Step Regions cleanly.
@MainActor struct StudioPianoRollView: View {
    @ObservedObject var engine: StudioAudioEngine
    let track: StudioTrack
    let synthConfig: SynthTrackConfig

    @State private var snapBeats: Double = 0.25 // 1/16 default
    @State private var defaultNoteLengthBeats: Double = 0 // 0 = follow grid, or explicit 0.25/0.5/1/2/4
    @State private var pixelsPerBeat: CGFloat = 112
    @State private var rowHeight: CGFloat = 14
    @State private var selectedNoteID: UInt32?
    @State private var showVelocityLane: Bool = true
    @State private var dragReadout: String?

    // Drag interaction state
    private enum DragKind {
        case create(noteID: UInt32, originBeat: Double, midiNote: UInt8)
        case move(noteID: UInt32, initialStart: Double, initialPitch: Int, startLoc: CGPoint)
        case resize(noteID: UInt32, initialDuration: Double, startX: CGFloat)
    }
    @State private var activeDrag: DragKind?

    private let lowestMIDI = 24  // C1
    private let highestMIDI = 84 // C6
    private let keyWidth: CGFloat = 54

    private var pitchCount: Int { highestMIDI - lowestMIDI + 1 }

    private var activeClip: TrackClip? {
        if let cid = engine.selectedClipID,
           let clip = track.clips.first(where: { $0.id == cid }) {
            return clip
        }
        return track.clips.first
    }

    var body: some View {
        VStack(spacing: 0) {
            if let clip = activeClip {
                switch clip.payload {
                case let .midi(midiData):
                    midiEditor(clip: clip, midi: midiData)
                case let .synthStepPattern(patternID):
                    if let stepPat = engine.project.synthStepPatterns[patternID] {
                        stepPatternBridgeBanner(clip: clip, pattern: stepPat)
                    } else {
                        emptyState
                    }
                case .drumPattern:
                    emptyState
                }
            } else {
                emptyState
            }
        }
        .background(StudioPalette.bgDeep)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "pianokeys")
                .font(.system(size: 32))
                .foregroundStyle(StudioPalette.textMuted)
            Text("Keine Synth-Region auf dieser Spur ausgewählt")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(StudioPalette.textSecondary)
            Text("Erstelle eine neue MIDI-Region oder schalte die Spur auf REC und spiele direkt ein.")
                .font(.system(size: 11))
                .foregroundStyle(StudioPalette.textMuted)
            Button("Neue MIDI-Region (4 Takte)") {
                engine.createClip(trackID: track.id, startBeat: engine.playheadBeat, durationBeats: 16)
            }
            .buttonStyle(.borderedProminent)
            .tint(StudioPalette.color(for: track.color))
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func stepPatternBridgeBanner(clip: TrackClip, pattern: SynthStepPatternData) -> some View {
        VStack(spacing: 12) {
            Spacer()
            Text("Step-Pattern „\(pattern.name)“ (\(pattern.stepCount) Steps)")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(StudioPalette.textPrimary)
            Text("Konvertiere dieses Step-Pattern in eine freie MIDI-Region, um es im großen Studio Piano Roll zu bearbeiten.")
                .font(.system(size: 11))
                .foregroundStyle(StudioPalette.textSecondary)
            Button("In MIDI-Region umwandeln") {
                var notes: [SynthNoteEvent] = []
                var nextID: UInt32 = 1
                let stepDur = pattern.stepDurationBeats
                for i in 0..<pattern.stepCount {
                    let s = pattern.steps[i]
                    guard !s.isRest else { continue }
                    let dur = s.isSlide ? stepDur * 1.05 : stepDur * Double(s.gateFraction)
                    notes.append(SynthNoteEvent(
                        id: nextID,
                        midiNote: UInt8(max(0, min(127, s.midiNoteNumber))),
                        startBeat: Double(i) * stepDur,
                        durationBeats: dur,
                        velocity: s.isAccent ? 0.96 : 0.80,
                        isAccent: s.isAccent
                    ))
                    nextID += 1
                }
                let midi = MIDIRegionData(notes: notes, lengthBeats: max(1, pattern.durationBeats))
                if let slot = engine.trackSlot(for: track.id),
                   let idx = engine.project.tracks[slot].clips.firstIndex(where: { $0.id == clip.id }) {
                    engine.project.tracks[slot].clips[idx].payload = .midi(midi)
                    engine.publishTimeline()
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(StudioPalette.color(for: track.color))
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func midiEditor(clip: TrackClip, midi: MIDIRegionData) -> some View {
        let tint = StudioPalette.color(for: track.color)
        let selectedNote = selectedNoteID.flatMap { id in midi.notes.first(where: { $0.id == id }) }

        return VStack(spacing: 0) {
            // Piano Roll Toolbar
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "pianokeys")
                        .foregroundStyle(tint)
                    Text("PIANO ROLL · \(clip.name)")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(StudioPalette.textPrimary)
                }

                Divider().frame(height: 16).background(StudioPalette.border)

                // Snap Selector
                Menu {
                    Button("Aus (Frei)") { snapBeats = 0 }
                    Button("1/4 Takt") { snapBeats = 1.0 }
                    Button("1/8") { snapBeats = 0.5 }
                    Button("1/16") { snapBeats = 0.25 }
                    Button("1/32") { snapBeats = 0.125 }
                    Button("1/16 Triole") { snapBeats = 1.0 / 6.0 }
                } label: {
                    Text("Raster: \(snapLabel) ▾")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(StudioPalette.textPrimary)
                        .padding(.horizontal, 7).frame(height: 20)
                        .background(LinearGradient(colors: [Color(white: 0.25), Color(white: 0.08)], startPoint: .top, endPoint: .bottom))
                        .clipShape(RoundedRectangle(cornerRadius: 3.5))
                        .overlay(RoundedRectangle(cornerRadius: 3.5).stroke(Color.black, lineWidth: 1))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                // Default Draw Note Length Selector
                Menu {
                    Button("Wie Raster") { defaultNoteLengthBeats = 0 }
                    Button("1/16") { defaultNoteLengthBeats = 0.25 }
                    Button("1/8") { defaultNoteLengthBeats = 0.5 }
                    Button("1/4") { defaultNoteLengthBeats = 1.0 }
                    Button("1/2") { defaultNoteLengthBeats = 2.0 }
                    Button("1 Takt") { defaultNoteLengthBeats = 4.0 }
                } label: {
                    Text("Länge: \(defaultLengthLabel) ▾")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(StudioPalette.textPrimary)
                        .padding(.horizontal, 7).frame(height: 20)
                        .background(LinearGradient(colors: [Color(white: 0.25), Color(white: 0.08)], startPoint: .top, endPoint: .bottom))
                        .clipShape(RoundedRectangle(cornerRadius: 3.5))
                        .overlay(RoundedRectangle(cornerRadius: 3.5).stroke(Color.black, lineWidth: 1))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Standard-Notenlänge beim Klicken; Ziehen nach rechts zeichnet beliebig längere Noten")

                // Region Loop Length
                Menu {
                    ForEach([1, 2, 4, 8, 16, 32], id: \.self) { bars in
                        Button("\(bars) Takte (\(bars * 4) Beats)") {
                            engine.updateMIDIRegion(trackID: track.id, clipID: clip.id) { data in
                                data.lengthBeats = Double(bars * 4)
                                data.notes.removeAll { $0.startBeat >= data.lengthBeats }
                            }
                        }
                    }
                } label: {
                    Text("Loop: \(String(format: "%.0f", midi.lengthBeats / 4)) T ▾")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(StudioPalette.textPrimary)
                        .padding(.horizontal, 7).frame(height: 20)
                        .background(LinearGradient(colors: [Color(white: 0.25), Color(white: 0.08)], startPoint: .top, endPoint: .bottom))
                        .clipShape(RoundedRectangle(cornerRadius: 3.5))
                        .overlay(RoundedRectangle(cornerRadius: 3.5).stroke(Color.black, lineWidth: 1))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                StudioPillButton(title: "Quantisieren", compact: true) {
                    engine.quantizeMIDIRegion(trackID: track.id, clipID: clip.id, gridBeats: snapBeats > 0 ? snapBeats : 0.25, quantizeLength: true)
                }
                .help("Start & Länge aller Noten auf das gewählte Raster quantisieren")

                StudioPillButton(title: "Q-Start", compact: true) {
                    engine.quantizeMIDIRegion(trackID: track.id, clipID: clip.id, gridBeats: snapBeats > 0 ? snapBeats : 0.25, quantizeLength: false)
                }
                .help("Nur Noten-Start auf das gewählte Raster quantisieren (Längen bleiben erhalten)")

                if let sel = selectedNote {
                    Divider().frame(height: 16).background(StudioPalette.border)
                    Text("\(Self.noteName(Int(sel.midiNote))) · \(Self.durationLabel(sel.durationBeats))")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(RackDesign.amber)
                    StudioPillButton(title: "L−", compact: true) {
                        let step = snapBeats > 0 ? snapBeats : 0.25
                        engine.updateMIDIRegion(trackID: track.id, clipID: clip.id) { data in
                            if let idx = data.notes.firstIndex(where: { $0.id == sel.id }) {
                                data.notes[idx].durationBeats = max(step, data.notes[idx].durationBeats - step)
                            }
                        }
                    }
                    .help("Ausgewählte Note verkürzen")
                    StudioPillButton(title: "L+", compact: true) {
                        let step = snapBeats > 0 ? snapBeats : 0.25
                        engine.updateMIDIRegion(trackID: track.id, clipID: clip.id) { data in
                            if let idx = data.notes.firstIndex(where: { $0.id == sel.id }) {
                                data.notes[idx].durationBeats = min(data.lengthBeats - data.notes[idx].startBeat, data.notes[idx].durationBeats + step)
                            }
                        }
                    }
                    .help("Ausgewählte Note verlängern")
                    StudioPillButton(title: "ACC", active: sel.isAccent, tint: StudioPalette.accentAmber, compact: true) {
                        engine.updateMIDIRegion(trackID: track.id, clipID: clip.id) { data in
                            if let idx = data.notes.firstIndex(where: { $0.id == sel.id }) {
                                data.notes[idx].isAccent.toggle()
                            }
                        }
                    }
                    StudioPillButton(title: "×", active: false, tint: StudioPalette.accentCrimson, compact: true) {
                        engine.updateMIDIRegion(trackID: track.id, clipID: clip.id) { data in
                            data.notes.removeAll { $0.id == sel.id }
                        }
                        selectedNoteID = nil
                    }
                    .help("Ausgewählte Note löschen")
                }

                Spacer()

                if let readout = dragReadout {
                    StudioLEDWindow(text: readout, color: RackDesign.amber, fontSize: 10, height: 19)
                } else {
                    Text("Ziehen: lange Note · Rechter Rand: Länge · Doppelklick: Löschen")
                        .font(.system(size: 9))
                        .foregroundStyle(StudioPalette.textMuted)
                        .lineLimit(1)
                }

                StudioPillButton(title: "Vel", active: showVelocityLane, tint: tint, compact: true) {
                    showVelocityLane.toggle()
                }

                HStack(spacing: 3) {
                    StudioPillButton(title: "−", compact: true) { pixelsPerBeat = max(48, pixelsPerBeat - 24) }
                    StudioPillButton(title: "+", compact: true) { pixelsPerBeat = min(260, pixelsPerBeat + 24) }
                }

                StudioPillButton(title: "Leeren", compact: true) {
                    engine.updateMIDIRegion(trackID: track.id, clipID: clip.id) { $0.notes.removeAll() }
                    selectedNoteID = nil
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(StudioPalette.bgHeader)

            Divider().background(StudioPalette.border)

            // Main Piano Keyboard + Note Grid
            let gridWidth = max(600, CGFloat(midi.lengthBeats) * pixelsPerBeat)
            let gridHeight = CGFloat(pitchCount) * rowHeight

            ScrollViewReader { scrollProxy in
                ScrollView(.vertical) {
                    HStack(alignment: .top, spacing: 0) {
                        // Left Piano Keys (C6 down to C1)
                        VStack(spacing: 0) {
                            Color.clear.frame(height: 20).background(StudioPalette.bgHeader)
                            ForEach((lowestMIDI...highestMIDI).reversed(), id: \.self) { midiPitch in
                                pianoKeyRow(pitch: midiPitch)
                                    .id(midiPitch)
                            }
                        }
                        .frame(width: keyWidth)
                        .background(StudioPalette.bgPanel)

                        Divider().background(StudioPalette.borderStrong)

                        // Horizontal Scrollable Note Grid + Ruler
                        ScrollView(.horizontal) {
                            VStack(alignment: .leading, spacing: 0) {
                                // Beat / Bar Ruler
                                Canvas { ctx, size in
                                    ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(StudioPalette.bgHeader))
                                    let totalBeats = Int(ceil(midi.lengthBeats))
                                    for b in 0...totalBeats {
                                        let x = CGFloat(b) * pixelsPerBeat
                                        let isBar = (b % 4 == 0)
                                        var tick = Path()
                                        tick.move(to: CGPoint(x: x, y: isBar ? 0 : 10))
                                        tick.addLine(to: CGPoint(x: x, y: size.height))
                                        ctx.stroke(tick, with: .color(isBar ? Color.white.opacity(0.3) : Color.white.opacity(0.12)), lineWidth: 1)
                                        if isBar {
                                            ctx.draw(
                                                Text("Takt \(b / 4 + 1)").font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundColor(StudioPalette.textSecondary),
                                                at: CGPoint(x: x + 22, y: 10)
                                            )
                                        }
                                    }
                                }
                                .frame(width: gridWidth, height: 20)

                                // Note Grid Canvas
                                ZStack(alignment: .topLeading) {
                                    Canvas { ctx, size in
                                        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(StudioPalette.bgDeep))

                                        // Horizontal pitch lanes
                                        for row in 0..<pitchCount {
                                            let pitch = highestMIDI - row
                                            let y = CGFloat(row) * rowHeight
                                            let isBlack = Self.isBlackKey(pitch)
                                            let isC = (pitch % 12 == 0)
                                            if !isBlack {
                                                ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: rowHeight)),
                                                         with: .color(Color.white.opacity(isC ? 0.045 : 0.025)))
                                            }
                                            var hLine = Path()
                                            hLine.move(to: CGPoint(x: 0, y: y + rowHeight))
                                            hLine.addLine(to: CGPoint(x: size.width, y: y + rowHeight))
                                            ctx.stroke(hLine, with: .color(isC ? Color.white.opacity(0.14) : Color.white.opacity(0.04)), lineWidth: 1)
                                        }

                                        // Vertical grid lines (1/16, Beat, Bar)
                                        let subStep = snapBeats > 0 ? snapBeats : 0.25
                                        var b = 0.0
                                        while b <= midi.lengthBeats + 1e-6 {
                                            let x = CGFloat(b) * pixelsPerBeat
                                            let isBar = abs(b.truncatingRemainder(dividingBy: 4.0)) < 1e-4
                                            let isBeat = abs(b.truncatingRemainder(dividingBy: 1.0)) < 1e-4
                                            var line = Path()
                                            line.move(to: CGPoint(x: x, y: 0))
                                            line.addLine(to: CGPoint(x: x, y: size.height))
                                            let color: Color = isBar ? Color.white.opacity(0.24) : (isBeat ? Color.white.opacity(0.11) : Color.white.opacity(0.04))
                                            ctx.stroke(line, with: .color(color), lineWidth: isBar ? 1.4 : 1)
                                            b += subStep
                                        }

                                        // Notes
                                        for note in midi.notes {
                                            let pitch = Int(note.midiNote)
                                            guard pitch >= lowestMIDI && pitch <= highestMIDI else { continue }
                                            let row = highestMIDI - pitch
                                            let x = CGFloat(note.startBeat) * pixelsPerBeat
                                            let w = max(8, CGFloat(note.durationBeats) * pixelsPerBeat - 1)
                                            let y = CGFloat(row) * rowHeight + 1
                                            let rect = CGRect(x: x, y: y, width: w, height: rowHeight - 2)

                                            let isSelected = (note.id == selectedNoteID)
                                            let baseColor = note.isAccent ? StudioPalette.accentAmber : tint
                                            ctx.fill(Path(roundedRect: rect, cornerRadius: 3),
                                                     with: .color(baseColor.opacity(0.45 + 0.50 * Double(note.velocity))))
                                            ctx.stroke(Path(roundedRect: rect, cornerRadius: 3),
                                                       with: .color(isSelected ? Color.white : Color.black.opacity(0.85)),
                                                       lineWidth: isSelected ? 1.8 : 1.0)

                                            // Visible right-edge resize grip handle
                                            let gripW = min(5.0, max(2.5, w * 0.22))
                                            let gripRect = CGRect(x: rect.maxX - gripW, y: rect.minY + 1, width: gripW, height: max(2, rect.height - 2))
                                            ctx.fill(Path(roundedRect: gripRect, cornerRadius: 1),
                                                     with: .color(Color.white.opacity(isSelected ? 0.85 : 0.45)))

                                            if w >= 24 {
                                                ctx.draw(
                                                    Text(Self.noteName(pitch))
                                                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                                        .foregroundColor(.black.opacity(0.85)),
                                                    at: CGPoint(x: x + 13, y: y + (rowHeight - 2) * 0.5)
                                                )
                                            }
                                        }

                                        // Playhead inside this clip
                                        if engine.playheadBeat >= clip.startBeat && engine.playheadBeat <= clip.endBeat {
                                            let rel = engine.playheadBeat - clip.startBeat + clip.contentOffsetBeats
                                            let local = clip.loopEnabled ? rel.truncatingRemainder(dividingBy: max(0.25, midi.lengthBeats)) : rel
                                            let px = CGFloat(local) * pixelsPerBeat
                                            var ph = Path()
                                            ph.move(to: CGPoint(x: px, y: 0))
                                            ph.addLine(to: CGPoint(x: px, y: size.height))
                                            ctx.stroke(ph, with: .color(StudioPalette.accentAmber), lineWidth: 2)
                                        }
                                    }
                                    .frame(width: gridWidth, height: gridHeight)
                                    .contentShape(Rectangle())
                                    .gesture(
                                        DragGesture(minimumDistance: 0)
                                            .onChanged { g in
                                                handleGridDragChanged(g: g, clip: clip, midi: midi)
                                            }
                                            .onEnded { _ in
                                                activeDrag = nil
                                                dragReadout = nil
                                            }
                                    )
                                    .onTapGesture(count: 2) { loc in
                                        if let hit = hitTestNote(at: loc, midi: midi) {
                                            engine.updateMIDIRegion(trackID: track.id, clipID: clip.id) { data in
                                                data.notes.removeAll { $0.id == hit.id }
                                            }
                                            if selectedNoteID == hit.id { selectedNoteID = nil }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .onAppear {
                    // Scroll naturally to middle register around C3 (MIDI 48)
                    DispatchQueue.main.async {
                        scrollProxy.scrollTo(48, anchor: .center)
                    }
                }
            }

            if showVelocityLane {
                Divider().background(StudioPalette.border)
                velocityLane(clip: clip, midi: midi, tint: tint, gridWidth: gridWidth)
            }
        }
    }

    private func pianoKeyRow(pitch: Int) -> some View {
        let isBlack = Self.isBlackKey(pitch)
        let isC = (pitch % 12 == 0)
        return Button {
            engine.liveNoteOn(midiNote: UInt8(pitch), velocity: 0.85, accent: false, trackID: track.id)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                engine.liveNoteOff(midiNote: UInt8(pitch), trackID: track.id)
            }
        } label: {
            HStack {
                Spacer()
                if isC {
                    Text(Self.noteName(pitch))
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color.black.opacity(0.8))
                        .padding(.trailing, 4)
                }
            }
            .frame(width: keyWidth, height: rowHeight)
            .background(isBlack ? Color(white: 0.14) : Color(white: 0.84))
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color.black.opacity(0.35)).frame(height: 0.7)
            }
        }
        .buttonStyle(.plain)
    }

    private func velocityLane(clip: TrackClip, midi: MIDIRegionData, tint: Color, gridWidth: CGFloat) -> some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("VELOCITY")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(StudioPalette.textSecondary)
                Text("Ziehen ändert Anschlagstärke")
                    .font(.system(size: 8))
                    .foregroundStyle(StudioPalette.textMuted)
            }
            .padding(.horizontal, 6)
            .frame(width: keyWidth, height: 56, alignment: .leading)
            .background(StudioPalette.bgPanel)

            Divider().background(StudioPalette.borderStrong)

            ScrollView(.horizontal) {
                Canvas { ctx, size in
                    ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(StudioPalette.bgDeep))
                    for note in midi.notes {
                        let x = CGFloat(note.startBeat) * pixelsPerBeat
                        let h = max(4, (size.height - 8) * CGFloat(note.velocity))
                        let bar = CGRect(x: x + 1, y: size.height - 4 - h, width: 7, height: h)
                        let color = note.isAccent ? StudioPalette.accentAmber : tint
                        ctx.fill(Path(roundedRect: bar, cornerRadius: 2), with: .color(color))
                    }
                }
                .frame(width: gridWidth, height: 56)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { g in
                            let beat = Double(g.location.x / pixelsPerBeat)
                            let frac = Float(1.0 - max(0.05, min(1.0, (g.location.y - 4) / 48.0)))
                            if let nearest = midi.notes.min(by: { abs($0.startBeat - beat) < abs($1.startBeat - beat) }),
                               abs(nearest.startBeat - beat) < 0.25 {
                                engine.updateMIDIRegion(trackID: track.id, clipID: clip.id, recordUndo: false) { data in
                                    if let idx = data.notes.firstIndex(where: { $0.id == nearest.id }) {
                                        data.notes[idx].velocity = frac
                                    }
                                }
                            }
                        }
                )
            }
        }
        .frame(height: 56)
    }

    // MARK: - Piano Roll Interaction Helpers

    private func snap(_ beat: Double) -> Double {
        guard snapBeats > 0 else { return max(0, beat) }
        return max(0, (beat / snapBeats).rounded(.down) * snapBeats)
    }

    private func hitTestNote(at point: CGPoint, midi: MIDIRegionData) -> SynthNoteEvent? {
        for note in midi.notes.reversed() {
            let pitch = Int(note.midiNote)
            let row = highestMIDI - pitch
            let rect = CGRect(
                x: CGFloat(note.startBeat) * pixelsPerBeat,
                y: CGFloat(row) * rowHeight,
                width: max(10, CGFloat(note.durationBeats) * pixelsPerBeat),
                height: rowHeight
            )
            if rect.contains(point) { return note }
        }
        return nil
    }

    private func handleGridDragChanged(g: DragGesture.Value, clip: TrackClip, midi: MIDIRegionData) {
        if activeDrag == nil {
            if let hit = hitTestNote(at: g.startLocation, midi: midi) {
                selectedNoteID = hit.id
                let noteW = max(10, CGFloat(hit.durationBeats) * pixelsPerBeat)
                let rightEdge = CGFloat(hit.startBeat) * pixelsPerBeat + noteW
                let edgeZone = min(11, max(6, noteW * 0.35))
                if rightEdge - g.startLocation.x <= edgeZone && g.startLocation.x <= rightEdge + 5 {
                    engine.updateMIDIRegion(trackID: track.id, clipID: clip.id, recordUndo: true) { _ in }
                    activeDrag = .resize(noteID: hit.id, initialDuration: hit.durationBeats, startX: g.startLocation.x)
                    dragReadout = "\(Self.noteName(Int(hit.midiNote))) · \(Self.durationLabel(hit.durationBeats))"
                } else {
                    engine.updateMIDIRegion(trackID: track.id, clipID: clip.id, recordUndo: true) { _ in }
                    activeDrag = .move(noteID: hit.id, initialStart: hit.startBeat, initialPitch: Int(hit.midiNote), startLoc: g.startLocation)
                    dragReadout = "\(Self.noteName(Int(hit.midiNote)))"
                }
            } else {
                let row = max(0, min(pitchCount - 1, Int(g.startLocation.y / rowHeight)))
                let pitch = UInt8(highestMIDI - row)
                let startBeat = min(max(0, midi.lengthBeats - 0.125), snap(Double(g.startLocation.x / pixelsPerBeat)))
                let stepUnit = max(0.125, snapBeats > 0 ? snapBeats : 0.25)
                let defaultDur = min(midi.lengthBeats - startBeat, defaultNoteLengthBeats > 0 ? defaultNoteLengthBeats : stepUnit)
                let nextID = (midi.notes.map(\.id).max() ?? 0) + 1
                let newNote = SynthNoteEvent(id: nextID, midiNote: pitch, startBeat: startBeat, durationBeats: defaultDur, velocity: 0.85, isAccent: NSEvent.modifierFlags.contains(.shift))
                engine.updateMIDIRegion(trackID: track.id, clipID: clip.id, recordUndo: true) { $0.notes.append(newNote) }
                selectedNoteID = nextID
                activeDrag = .create(noteID: nextID, originBeat: startBeat, midiNote: pitch)
                dragReadout = "\(Self.noteName(Int(pitch))) · \(Self.durationLabel(defaultDur))"
                engine.liveNoteOn(midiNote: pitch, velocity: 0.85, accent: newNote.isAccent, trackID: track.id)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                    engine.liveNoteOff(midiNote: pitch, trackID: track.id)
                }
            }
            return
        }

        switch activeDrag {
        case let .create(noteID, originBeat, midiNote):
            let rawEnd = Double(g.location.x / pixelsPerBeat)
            let stepUnit = snapBeats > 0 ? snapBeats : 0.125
            let rawLen = rawEnd - originBeat
            if rawLen > stepUnit * 0.55 {
                let newDur = max(stepUnit, min(midi.lengthBeats - originBeat, (snapBeats > 0 ? ceil(rawLen / snapBeats) * snapBeats : rawLen)))
                dragReadout = "\(Self.noteName(Int(midiNote))) · \(Self.durationLabel(newDur))"
                engine.updateMIDIRegion(trackID: track.id, clipID: clip.id, recordUndo: false) { data in
                    if let idx = data.notes.firstIndex(where: { $0.id == noteID }) {
                        data.notes[idx].durationBeats = newDur
                    }
                }
            }
        case let .move(noteID, initialStart, initialPitch, startLoc):
            let dxBeats = Double((g.location.x - startLoc.x) / pixelsPerBeat)
            let dyRows = Int(((g.location.y - startLoc.y) / rowHeight).rounded())
            let rawStart = initialStart + dxBeats
            let targetStart = snapBeats > 0 ? (rawStart / snapBeats).rounded() * snapBeats : rawStart
            let clampedStart = max(0, min(midi.lengthBeats - 0.125, targetStart))
            let targetPitch = UInt8(max(lowestMIDI, min(highestMIDI, initialPitch - dyRows)))
            dragReadout = "\(Self.noteName(Int(targetPitch)))"
            engine.updateMIDIRegion(trackID: track.id, clipID: clip.id, recordUndo: false) { data in
                if let idx = data.notes.firstIndex(where: { $0.id == noteID }) {
                    data.notes[idx].startBeat = clampedStart
                    data.notes[idx].midiNote = targetPitch
                }
            }
        case let .resize(noteID, initialDuration, startX):
            let dxBeats = Double((g.location.x - startX) / pixelsPerBeat)
            let minDur = snapBeats > 0 ? snapBeats : 0.0625
            let rawDur = initialDuration + dxBeats
            let targetDur = snapBeats > 0 ? max(minDur, (rawDur / snapBeats).rounded() * snapBeats) : max(minDur, rawDur)
            engine.updateMIDIRegion(trackID: track.id, clipID: clip.id, recordUndo: false) { data in
                if let idx = data.notes.firstIndex(where: { $0.id == noteID }) {
                    let clamped = min(midi.lengthBeats - data.notes[idx].startBeat, targetDur)
                    data.notes[idx].durationBeats = clamped
                    dragReadout = "\(Self.noteName(Int(data.notes[idx].midiNote))) · \(Self.durationLabel(clamped))"
                }
            }
        case .none:
            break
        }
    }

    private var defaultLengthLabel: String {
        if defaultNoteLengthBeats <= 0 { return "Raster" }
        return Self.durationLabel(defaultNoteLengthBeats)
    }

    private static func durationLabel(_ beats: Double) -> String {
        if abs(beats - 4.0) < 0.02 { return "1 Takt" }
        if abs(beats - 2.0) < 0.02 { return "1/2" }
        if abs(beats - 1.0) < 0.02 { return "1/4" }
        if abs(beats - 0.5) < 0.02 { return "1/8" }
        if abs(beats - 0.25) < 0.02 { return "1/16" }
        if abs(beats - 0.125) < 0.02 { return "1/32" }
        if abs(beats - (1.0 / 6.0)) < 0.015 { return "1/16T" }
        return String(format: "%.2f B", beats)
    }

    private var snapLabel: String {
        if snapBeats <= 0 { return "Frei" }
        if abs(snapBeats - 1.0) < 1e-4 { return "1/4" }
        if abs(snapBeats - 0.5) < 1e-4 { return "1/8" }
        if abs(snapBeats - 0.25) < 1e-4 { return "1/16" }
        if abs(snapBeats - 0.125) < 1e-4 { return "1/32" }
        return "1/16T"
    }

    private static func isBlackKey(_ midi: Int) -> Bool {
        [1, 3, 6, 8, 10].contains(midi % 12)
    }

    private static func noteName(_ midi: Int) -> String {
        let names = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]
        return "\(names[midi % 12])\(midi / 12 - 1)"
    }
}
