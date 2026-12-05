import AppKit
import RedbirdCore
import SwiftUI

/// Bottom Arrangement / Track Area in Logic Pro / Studio One style.
/// Features bank-free movable & loopable Pattern Regions and Free MIDI Regions,
/// plus dedicated compact track headers alongside every lane for instant visual alignment.
@MainActor struct StudioTrackAreaView: View {
    @ObservedObject var engine: StudioAudioEngine

    @State private var pixelsPerBeat: CGFloat = 28
    @State private var snapBeats: Double = 4.0 // 1 bar default
    @State private var dragPreviewOffset: CGSize = .zero
    @State private var draggingClipID: UUID?
    @State private var resizingClipID: UUID?
    @State private var resizeDeltaBeats: Double = 0

    private let laneHeaderWidth: CGFloat = 178
    private let laneHeight: CGFloat = 46
    private let rulerHeight: CGFloat = 26

    private var visibleBeats: Double {
        max(64.0, engine.project.durationBeats + 16.0)
    }

    private var timelineWidth: CGFloat {
        max(800, CGFloat(visibleBeats) * pixelsPerBeat)
    }

    var body: some View {
        VStack(spacing: 0) {
            arrangementToolbar
            Divider().background(StudioPalette.border)
            ScrollView(.vertical) {
                HStack(alignment: .top, spacing: 0) {
                    // Additional compact Track Headers synced 1:1 with each Arrangement Lane
                    VStack(spacing: 0) {
                        HStack {
                            Text("TRACK AREA")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundStyle(StudioPalette.textMuted)
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .frame(width: laneHeaderWidth, height: rulerHeight)
                        .background(StudioPalette.bgHeader)

                        ForEach(engine.project.tracks) { track in
                            compactLaneHeader(track: track)
                        }
                    }
                    .frame(width: laneHeaderWidth)
                    .background(StudioPalette.bgPanel)

                    Divider().background(StudioPalette.borderStrong)

                    // Horizontally scrollable Ruler + Lanes + Regions + Playhead
                    ScrollView(.horizontal) {
                        VStack(alignment: .leading, spacing: 0) {
                            timelineRuler
                            ZStack(alignment: .topLeading) {
                                // Background bar grid
                                gridBackdrop
                                // Track lanes & regions
                                VStack(spacing: 0) {
                                    ForEach(engine.project.tracks) { track in
                                        trackLane(track: track)
                                    }
                                }
                                // Global Playhead line
                                let px = CGFloat(engine.playheadBeat) * pixelsPerBeat
                                Rectangle()
                                    .fill(StudioPalette.accentAmber)
                                    .frame(width: 2, height: max(laneHeight, CGFloat(engine.project.tracks.count) * laneHeight))
                                    .offset(x: px)
                                    .allowsHitTesting(false)
                            }
                            .frame(width: timelineWidth, height: max(laneHeight, CGFloat(engine.project.tracks.count) * laneHeight), alignment: .topLeading)
                        }
                    }
                }
            }
        }
        .background(StudioPalette.bgDeep)
    }

    private var arrangementToolbar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 5) {
                Image(systemName: "timeline.selection")
                    .foregroundStyle(StudioPalette.accentAmber)
                Text("ARRANGEMENT · REGIONS")
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(StudioPalette.textPrimary)
            }

            Divider().frame(height: 16).background(StudioPalette.border)

            // Cycle Loop Controls
            StudioPillButton(title: "CYCLE", active: engine.project.cycleEnabled, tint: StudioPalette.accentAmber, compact: true) {
                engine.setCycle(enabled: !engine.project.cycleEnabled)
            }
            HStack(spacing: 4) {
                Text("T\(Int(engine.project.cycleStartBeat / 4) + 1)–T\(Int(engine.project.cycleEndBeat / 4))")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(StudioPalette.textSecondary)
                Menu {
                    ForEach([4, 8, 16, 32, 64], id: \.self) { beats in
                        Button("\(beats / 4) Takte Loop") {
                            engine.setCycle(enabled: true, startBeat: engine.project.cycleStartBeat, endBeat: engine.project.cycleStartBeat + Double(beats))
                        }
                    }
                } label: {
                    Text("▾")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(StudioPalette.textPrimary)
                        .padding(.horizontal, 4).frame(height: 18)
                        .background(StudioPalette.bgElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            Divider().frame(height: 16).background(StudioPalette.border)

            // Snap Selector
            Menu {
                Button("1 Takt") { snapBeats = 4.0 }
                Button("1/2 Takt") { snapBeats = 2.0 }
                Button("1 Beat") { snapBeats = 1.0 }
                Button("1/4 Beat (1/16)") { snapBeats = 0.25 }
            } label: {
                Text("Raster: \(snapBeats >= 4 ? "1 Takt" : (snapBeats >= 2 ? "1/2 T" : (snapBeats >= 1 ? "1 Beat" : "1/16"))) ▾")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(StudioPalette.textPrimary)
                    .padding(.horizontal, 7).frame(height: 20)
                    .background(StudioPalette.bgElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            if let track = engine.selectedTrack {
                StudioPillButton(title: "+ Region", compact: true) {
                    let nextStart = track.clips.map(\.endBeat).max() ?? 0
                    engine.createClip(trackID: track.id, startBeat: nextStart, durationBeats: 4)
                }
                if let cid = engine.selectedClipID, track.clips.contains(where: { $0.id == cid }) {
                    StudioPillButton(title: "Dupl.", compact: true) {
                        engine.duplicateClip(trackID: track.id, clipID: cid, asAlias: false)
                    }
                    StudioPillButton(title: "Teilen", compact: true) {
                        engine.splitClip(trackID: track.id, clipID: cid, atBeat: engine.playheadBeat)
                    }
                    StudioPillButton(title: "Löschen", tint: StudioPalette.accentCrimson, compact: true) {
                        engine.deleteClip(trackID: track.id, clipID: cid)
                    }
                }
            }

            Spacer()

            Text("Doppelklick: Neue Region · Ziehen: Verschieben · Rechter Rand: Loopen/Länge")
                .font(.system(size: 9.5))
                .foregroundStyle(StudioPalette.textMuted)
                .lineLimit(1)

            HStack(spacing: 3) {
                StudioPillButton(title: "−", compact: true) { pixelsPerBeat = max(12, pixelsPerBeat - 6) }
                StudioPillButton(title: "+", compact: true) { pixelsPerBeat = min(80, pixelsPerBeat + 6) }
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(StudioPalette.bgHeader)
    }

    private func compactLaneHeader(track: StudioTrack) -> some View {
        let isSelected = (engine.selectedTrackID == track.id)
        let tint = StudioPalette.color(for: track.color)

        return HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 1.5).fill(tint).frame(width: 3, height: 28)
            Image(systemName: track.kind == .drums ? "square.grid.3x3.fill" : "pianokeys")
                .font(.system(size: 10))
                .foregroundStyle(tint)
                .frame(width: 14)
            Text(track.name)
                .font(.system(size: 10.5, weight: isSelected ? .bold : .medium))
                .foregroundStyle(isSelected ? StudioPalette.textPrimary : StudioPalette.textSecondary)
                .lineLimit(1)
            Spacer(minLength: 2)
            StudioPillButton(title: "M", active: track.mixer.muted, tint: StudioPalette.accentAmber, compact: true) {
                engine.updateTrackMixer(trackID: track.id) { $0.muted.toggle() }
            }
            StudioPillButton(title: "S", active: track.mixer.soloed, tint: Color.yellow, compact: true) {
                engine.updateTrackMixer(trackID: track.id) { $0.soloed.toggle() }
            }
            StudioPillButton(title: "R", active: track.mixer.recordArmed, tint: StudioPalette.accentCrimson, compact: true) {
                engine.updateTrackMixer(trackID: track.id) { $0.recordArmed.toggle() }
            }
        }
        .padding(.horizontal, 7)
        .frame(width: laneHeaderWidth, height: laneHeight)
        .background(isSelected ? tint.opacity(0.14) : StudioPalette.bgPanel)
        .overlay(alignment: .bottom) {
            Rectangle().fill(StudioPalette.border).frame(height: 1)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            engine.selectedTrackID = track.id
        }
    }

    private var timelineRuler: some View {
        ZStack(alignment: .topLeading) {
            Canvas { ctx, size in
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(StudioPalette.bgHeader))

                // Cycle Loop Bar
                if engine.project.cycleEnabled {
                    let cx = CGFloat(engine.project.cycleStartBeat) * pixelsPerBeat
                    let cw = max(8, CGFloat(engine.project.cycleEndBeat - engine.project.cycleStartBeat) * pixelsPerBeat)
                    ctx.fill(Path(roundedRect: CGRect(x: cx, y: 2, width: cw, height: 8), cornerRadius: 2),
                             with: .color(StudioPalette.accentAmber.opacity(0.78)))
                }

                // Bar markers
                let totalBars = Int(ceil(visibleBeats / 4.0))
                for bar in 0...totalBars {
                    let x = CGFloat(bar * 4) * pixelsPerBeat
                    var line = Path()
                    line.move(to: CGPoint(x: x, y: 10))
                    line.addLine(to: CGPoint(x: x, y: size.height))
                    ctx.stroke(line, with: .color(Color.white.opacity(0.25)), lineWidth: 1)
                    ctx.draw(
                        Text("\(bar + 1)").font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundColor(StudioPalette.textSecondary),
                        at: CGPoint(x: x + 10, y: 18)
                    )
                }

                // Playhead triangle
                let px = CGFloat(engine.playheadBeat) * pixelsPerBeat
                var tri = Path()
                tri.move(to: CGPoint(x: px - 5, y: 10))
                tri.addLine(to: CGPoint(x: px + 5, y: 10))
                tri.addLine(to: CGPoint(x: px, y: 22))
                tri.closeSubpath()
                ctx.fill(tri, with: .color(StudioPalette.accentAmber))
            }
            .frame(width: timelineWidth, height: rulerHeight)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        let beat = max(0, Double(g.location.x / pixelsPerBeat))
                        let snapped = (beat / max(0.25, min(1.0, snapBeats))).rounded() * max(0.25, min(1.0, snapBeats))
                        engine.seek(toBeat: snapped)
                    }
            )
        }
    }

    private var gridBackdrop: some View {
        Canvas { ctx, size in
            let totalBeats = Int(ceil(visibleBeats))
            for b in 0...totalBeats {
                let x = CGFloat(b) * pixelsPerBeat
                let isBar = (b % 4 == 0)
                guard isBar || pixelsPerBeat >= 24 else { continue }
                var line = Path()
                line.move(to: CGPoint(x: x, y: 0))
                line.addLine(to: CGPoint(x: x, y: size.height))
                ctx.stroke(line, with: .color(isBar ? Color.white.opacity(0.14) : Color.white.opacity(0.04)), lineWidth: 1)
            }
        }
        .allowsHitTesting(false)
    }

    private func trackLane(track: StudioTrack) -> some View {
        let isSelectedTrack = (engine.selectedTrackID == track.id)
        let tint = StudioPalette.color(for: track.color)

        return ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(isSelectedTrack ? tint.opacity(0.04) : Color.clear)
                .frame(width: timelineWidth, height: laneHeight)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(StudioPalette.border).frame(height: 1)
                }
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { loc in
                    let rawBeat = Double(loc.x / pixelsPerBeat)
                    let start = floor(rawBeat / snapBeats) * snapBeats
                    engine.createClip(trackID: track.id, startBeat: start, durationBeats: max(4, snapBeats))
                }

            ForEach(track.clips) { clip in
                regionView(track: track, clip: clip)
            }
        }
        .frame(width: timelineWidth, height: laneHeight, alignment: .topLeading)
    }

    private func regionView(track: StudioTrack, clip: TrackClip) -> some View {
        let isSelected = (engine.selectedClipID == clip.id && engine.selectedTrackID == track.id)
        let tint = StudioPalette.color(for: clip.color ?? track.color)
        let effectiveDuration = (resizingClipID == clip.id) ? max(0.5, clip.durationBeats + resizeDeltaBeats) : clip.durationBeats
        let x = CGFloat(clip.startBeat) * pixelsPerBeat
        let width = max(18, CGFloat(effectiveDuration) * pixelsPerBeat - 1)
        let offsetX = (draggingClipID == clip.id) ? dragPreviewOffset.width : 0

        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 5)
                .fill(tint.opacity(isSelected ? 0.34 : 0.22))
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(isSelected ? Color.white : tint.opacity(0.85), lineWidth: isSelected ? 1.6 : 1)
                )

            VStack(alignment: .leading, spacing: 0) {
                // Header strip
                HStack(spacing: 4) {
                    Image(systemName: clipIcon(for: clip.payload))
                        .font(.system(size: 8.5, weight: .bold))
                    Text(clip.name)
                        .font(.system(size: 9.5, weight: .bold))
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if clip.loopEnabled {
                        Image(systemName: "repeat")
                            .font(.system(size: 8, weight: .bold))
                            .opacity(0.75)
                    }
                }
                .foregroundStyle(Color.black.opacity(0.9))
                .padding(.horizontal, 5)
                .frame(height: 15)
                .background(tint.opacity(0.92))
                .clipShape(RoundedRectangle(cornerRadius: 4))

                // Miniature Region Content Preview (Drums or Piano Notes!)
                regionPreviewCanvas(clip: clip, width: width, height: laneHeight - 21, tint: tint)
            }
            .padding(2)

            // Right-edge Loop / Trim resize handle
            HStack {
                Spacer()
                Rectangle()
                    .fill(Color.white.opacity(0.001))
                    .frame(width: 9, height: laneHeight - 4)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 1)
                            .onChanged { g in
                                resizingClipID = clip.id
                                let delta = Double(g.translation.width / pixelsPerBeat)
                                let snapped = (delta / snapBeats).rounded() * snapBeats
                                resizeDeltaBeats = snapped
                            }
                            .onEnded { _ in
                                let finalDur = max(0.5, clip.durationBeats + resizeDeltaBeats)
                                resizingClipID = nil
                                resizeDeltaBeats = 0
                                engine.resizeClip(trackID: track.id, clipID: clip.id, newDurationBeats: finalDur)
                            }
                    )
            }
        }
        .frame(width: width, height: laneHeight - 4)
        .offset(x: x + offsetX, y: 2)
        .onTapGesture {
            engine.selectedTrackID = track.id
            engine.selectedClipID = clip.id
        }
        .gesture(
            DragGesture(minimumDistance: 4)
                .onChanged { g in
                    draggingClipID = clip.id
                    dragPreviewOffset = g.translation
                }
                .onEnded { g in
                    let deltaBeats = Double(g.translation.width / pixelsPerBeat)
                    let rawStart = max(0, clip.startBeat + deltaBeats)
                    let snappedStart = (rawStart / snapBeats).rounded() * snapBeats
                    draggingClipID = nil
                    dragPreviewOffset = .zero
                    engine.moveClip(trackID: track.id, clipID: clip.id, newStartBeat: snappedStart)
                }
        )
        .contextMenu {
            Button("Duplizieren (Unabhängige Kopie)") { engine.duplicateClip(trackID: track.id, clipID: clip.id, asAlias: false) }
            if case .drumPattern = clip.payload {
                Button("Duplizieren (Alias / Verlinkt)") { engine.duplicateClip(trackID: track.id, clipID: clip.id, asAlias: true) }
                Button("Unabhängig machen (Unique)") { engine.makeClipUnique(trackID: track.id, clipID: clip.id) }
            }
            Button("Am Playhead teilen") { engine.splitClip(trackID: track.id, clipID: clip.id, atBeat: engine.playheadBeat) }
            Divider()
            Button("Löschen", role: .destructive) { engine.deleteClip(trackID: track.id, clipID: clip.id) }
        }
    }

    private func clipIcon(for payload: TrackClipPayload) -> String {
        switch payload {
        case .drumPattern: return "square.grid.2x2.fill"
        case .synthStepPattern: return "square.grid.3x1.below.line.grid.1x2"
        case .midi: return "pianokeys"
        }
    }

    @ViewBuilder
    private func regionPreviewCanvas(clip: TrackClip, width: CGFloat, height: CGFloat, tint: Color) -> some View {
        Canvas { ctx, size in
            switch clip.payload {
            case let .drumPattern(pid):
                guard let pat = engine.project.drumPatterns[pid] else { return }
                let loopBeats = max(0.25, pat.durationBeats)
                let reps = clip.loopEnabled ? max(1, Int(ceil(clip.durationBeats / loopBeats))) : 1
                for rep in 0..<reps {
                    let repStart = Double(rep) * loopBeats
                    if rep > 0 {
                        let lx = CGFloat(repStart) * pixelsPerBeat
                        var notch = Path()
                        notch.move(to: CGPoint(x: lx, y: 0))
                        notch.addLine(to: CGPoint(x: lx, y: size.height))
                        ctx.stroke(notch, with: .color(Color.white.opacity(0.22)), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                    }
                    for s in 0..<pat.stepCount {
                        let b = repStart + Double(s) * pat.stepDurationBeats
                        guard b < clip.durationBeats else { break }
                        let px = CGFloat(b) * pixelsPerBeat
                        for p in 0..<12 {
                            let cell = pat.padSteps[p][s]
                            guard cell.active else { continue }
                            let py = (CGFloat(p) / 12.0) * (size.height - 3) + 1
                            ctx.fill(Path(CGRect(x: px, y: py, width: max(2, pixelsPerBeat * 0.2), height: 2)),
                                     with: .color(cell.accent ? StudioPalette.accentAmber : Color.white.opacity(0.85)))
                        }
                    }
                }
            case let .midi(midi):
                let loopBeats = max(0.25, midi.lengthBeats)
                let reps = clip.loopEnabled ? max(1, Int(ceil(clip.durationBeats / loopBeats))) : 1
                let minP = Int(midi.notes.map(\.midiNote).min() ?? 36)
                let maxP = max(minP + 12, Int(midi.notes.map(\.midiNote).max() ?? 60))
                let span = Double(max(1, maxP - minP))
                for rep in 0..<reps {
                    let repStart = Double(rep) * loopBeats
                    if rep > 0 {
                        let lx = CGFloat(repStart) * pixelsPerBeat
                        var notch = Path()
                        notch.move(to: CGPoint(x: lx, y: 0))
                        notch.addLine(to: CGPoint(x: lx, y: size.height))
                        ctx.stroke(notch, with: .color(Color.white.opacity(0.22)), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                    }
                    for note in midi.notes {
                        let b = repStart + note.startBeat
                        guard b < clip.durationBeats else { continue }
                        let px = CGFloat(b) * pixelsPerBeat
                        let pw = max(2, CGFloat(min(note.durationBeats, clip.durationBeats - b)) * pixelsPerBeat)
                        let normY = 1.0 - (Double(Int(note.midiNote) - minP) / span)
                        let py = CGFloat(normY) * (size.height - 4) + 1
                        ctx.fill(Path(CGRect(x: px, y: py, width: pw, height: 2.5)),
                                 with: .color(note.isAccent ? StudioPalette.accentAmber : Color.white.opacity(0.88)))
                    }
                }
            case .synthStepPattern:
                break
            }
        }
        .frame(width: max(12, width - 4), height: max(8, height))
        .allowsHitTesting(false)
    }
}
