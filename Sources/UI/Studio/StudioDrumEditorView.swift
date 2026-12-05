import AppKit
import RedbirdCore
import SwiftUI

/// Dedicated Drum Pattern Editor for Unified Drum Machine tracks.
/// Replaces piano keys with instrument icons/names, couples pad selection to the top
/// Instrument Panel, and gives every pad & step its own independent Accent, Velocity and Flam.
@MainActor struct StudioDrumEditorView: View {
    enum BrushMode: String, CaseIterable, Identifiable {
        case normal = "Hit"
        case accent = "Accent"
        case ghost = "Ghost"
        case flam = "Flam"
        var id: String { rawValue }
    }

    @ObservedObject var engine: StudioAudioEngine
    let track: StudioTrack
    let kit: UnifiedDrumKit

    @State private var brush: BrushMode = .normal
    @State private var zoom: CGFloat = 1.0
    @State private var showVelocityLane: Bool = true
    @State private var dragPaintActive: Bool?

    private let headerWidth: CGFloat = 178
    private let rowHeight: CGFloat = 30
    private var stepWidth: CGFloat { 32 * zoom }

    private var activePatternContext: (clip: TrackClip, patternID: UUID, pattern: DrumPatternData)? {
        if let cid = engine.selectedClipID,
           let clip = track.clips.first(where: { $0.id == cid }),
           case let .drumPattern(pid) = clip.payload,
           let pat = engine.project.drumPatterns[pid] {
            return (clip, pid, pat)
        }
        for clip in track.clips {
            if case let .drumPattern(pid) = clip.payload, let pat = engine.project.drumPatterns[pid] {
                return (clip, pid, pat)
            }
        }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            if let ctx = activePatternContext {
                toolbar(patternID: ctx.patternID, pattern: ctx.pattern, clipName: ctx.clip.name)
                Divider().background(StudioPalette.border)
                gridArea(patternID: ctx.patternID, pattern: ctx.pattern)
                if showVelocityLane {
                    Divider().background(StudioPalette.border)
                    velocityAndAccentLane(patternID: ctx.patternID, pattern: ctx.pattern)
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
            Image(systemName: "square.grid.3x3")
                .font(.system(size: 32))
                .foregroundStyle(StudioPalette.textMuted)
            Text("Kein Drum-Pattern auf dieser Spur ausgewählt")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(StudioPalette.textSecondary)
            Button("Neues Drum-Pattern anlegen") {
                engine.createClip(trackID: track.id, startBeat: engine.playheadBeat, durationBeats: 4)
            }
            .buttonStyle(.borderedProminent)
            .tint(StudioPalette.accentAmber)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func toolbar(patternID: UUID, pattern: DrumPatternData, clipName: String) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "square.grid.3x3.fill")
                    .foregroundStyle(StudioPalette.color(for: track.color))
                Text("DRUM EDITOR · \(clipName)")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(StudioPalette.textPrimary)
            }

            Divider().frame(height: 16).background(StudioPalette.border)

            // Individual Accent / Hit / Ghost / Flam Brush Mode
            HStack(spacing: 3) {
                Text("PINSEL:")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(StudioPalette.textMuted)
                ForEach(BrushMode.allCases) { mode in
                    let tint: Color = switch mode {
                    case .normal: StudioPalette.accentCyan
                    case .accent: StudioPalette.accentAmber
                    case .ghost: Color(white: 0.65)
                    case .flam: Color.purple
                    }
                    StudioPillButton(title: mode.rawValue, active: brush == mode, tint: tint, compact: true) {
                        brush = mode
                    }
                }
            }

            Divider().frame(height: 16).background(StudioPalette.border)

            Menu {
                ForEach([8, 12, 16, 24, 32, 48, 64], id: \.self) { count in
                    Button("\(count) Steps") { engine.resizeDrumPattern(patternID: patternID, stepCount: count) }
                }
            } label: {
                Text("\(pattern.stepCount) Steps ▾")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(StudioPalette.textPrimary)
                    .padding(.horizontal, 7).frame(height: 20)
                    .background(StudioPalette.bgElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            StudioPillButton(title: "◀", compact: true) { engine.shiftDrumPattern(patternID: patternID, by: -1) }
                .help("Pattern um 1 Step nach links rotieren")
            StudioPillButton(title: "▶", compact: true) { engine.shiftDrumPattern(patternID: patternID, by: 1) }
                .help("Pattern um 1 Step nach rechts rotieren")

            Spacer()

            Text("⇧-Klick: Indiv. Accent · Klick links: Pad-Controls oben")
                .font(.system(size: 9.5))
                .foregroundStyle(StudioPalette.textMuted)
                .lineLimit(1)

            StudioPillButton(title: "Vel/Acc", active: showVelocityLane, tint: StudioPalette.accentAmber, compact: true) {
                showVelocityLane.toggle()
            }

            Menu {
                ForEach([("75%", CGFloat(0.75)), ("100%", CGFloat(1.0)), ("130%", CGFloat(1.3)), ("160%", CGFloat(1.6))], id: \.0) { label, val in
                    Button(label) { zoom = val }
                }
            } label: {
                Text("\(Int(zoom * 100))% ▾")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(StudioPalette.textPrimary)
                    .padding(.horizontal, 6).frame(height: 20)
                    .background(StudioPalette.bgElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            StudioPillButton(title: "Leeren", compact: true) {
                engine.clearDrumPattern(patternID: patternID)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 32)
        .background(StudioPalette.bgHeader)
    }

    private func gridArea(patternID: UUID, pattern: DrumPatternData) -> some View {
        let activeStep = engine.activeSteps[track.id] ?? -1
        let gridWidth = CGFloat(pattern.stepCount) * stepWidth
        let totalRowsHeight = CGFloat(kit.pads.count) * rowHeight

        return ScrollView(.vertical) {
            HStack(alignment: .top, spacing: 0) {
                // Left Instrument List with Icons (instead of Piano Keys!)
                VStack(spacing: 0) {
                    HStack {
                        Text("INSTRUMENT")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(StudioPalette.textMuted)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .frame(width: headerWidth, height: 22)
                    .background(StudioPalette.bgHeader)

                    ForEach(Array(kit.pads.enumerated()), id: \.element.id) { idx, pad in
                        padHeaderRow(pad: pad, padIndex: idx)
                    }
                }
                .frame(width: headerWidth)
                .background(StudioPalette.bgPanel)

                Divider().background(StudioPalette.borderStrong)

                // Step Matrix ScrollView
                ScrollView(.horizontal) {
                    VStack(alignment: .leading, spacing: 0) {
                        // Step Numbers Ruler
                        Canvas { ctx, size in
                            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(StudioPalette.bgHeader))
                            for s in 0..<pattern.stepCount {
                                let x = CGFloat(s) * stepWidth
                                let isBar = s % 16 == 0
                                let isBeat = s % 4 == 0
                                if s == activeStep {
                                    ctx.fill(Path(CGRect(x: x + 1, y: 2, width: stepWidth - 2, height: size.height - 4)),
                                             with: .color(StudioPalette.accentAmber.opacity(0.35)))
                                }
                                let textColor: Color = isBar ? StudioPalette.accentAmber : (isBeat ? StudioPalette.textPrimary : StudioPalette.textMuted)
                                ctx.draw(
                                    Text("\(s + 1)").font(.system(size: 9, weight: isBeat ? .bold : .regular, design: .monospaced)).foregroundColor(textColor),
                                    at: CGPoint(x: x + stepWidth * 0.5, y: size.height * 0.5)
                                )
                            }
                        }
                        .frame(width: max(gridWidth, 400), height: 22)

                        // Interactive Step Grid Canvas
                        Canvas { ctx, size in
                            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(StudioPalette.bgDeep))

                            for p in 0..<kit.pads.count {
                                let y = CGFloat(p) * rowHeight
                                let isSelectedPad = (p == track.selectedPadIndex)
                                let rowBg = isSelectedPad
                                    ? Color.white.opacity(0.055)
                                    : (p % 2 == 0 ? Color.white.opacity(0.015) : Color.clear)
                                if rowBg != .clear {
                                    ctx.fill(Path(CGRect(x: 0, y: y, width: gridWidth, height: rowHeight)), with: .color(rowBg))
                                }

                                let padColor = StudioPalette.color(for: kit.pads[p].color)

                                for s in 0..<pattern.stepCount {
                                    let x = CGFloat(s) * stepWidth
                                    let beatGroup = (s / 4) % 2 == 0
                                    let cellRect = CGRect(x: x + 2, y: y + 3, width: stepWidth - 4, height: rowHeight - 6)
                                    let baseFill = beatGroup ? Color.white.opacity(0.06) : Color.white.opacity(0.03)
                                    ctx.fill(Path(roundedRect: cellRect, cornerRadius: 4), with: .color(baseFill))

                                    if s == activeStep {
                                        ctx.fill(Path(roundedRect: cellRect, cornerRadius: 4),
                                                 with: .color(StudioPalette.accentAmber.opacity(0.14)))
                                    }

                                    let cell = pattern.padSteps[p][s]
                                    if cell.active {
                                        let velFrac = CGFloat(cell.velocity) / 127.0
                                        let fillH = max(5, cellRect.height * velFrac)
                                        let fillRect = CGRect(x: cellRect.minX, y: cellRect.maxY - fillH, width: cellRect.width, height: fillH)
                                        let hitColor: Color = cell.flam ? Color.purple : (cell.accent ? StudioPalette.accentAmber : padColor)
                                        ctx.fill(Path(roundedRect: fillRect, cornerRadius: 3.5),
                                                 with: .color(hitColor.opacity(cell.accent ? 0.95 : 0.78)))

                                        // Individual Accent highlight cap & luminous border
                                        if cell.accent {
                                            let cap = CGRect(x: cellRect.minX + 2, y: cellRect.minY + 1, width: cellRect.width - 4, height: 3)
                                            ctx.fill(Path(roundedRect: cap, cornerRadius: 1.5), with: .color(Color.white))
                                            ctx.stroke(Path(roundedRect: cellRect, cornerRadius: 4), with: .color(StudioPalette.accentAmber), lineWidth: 1.4)
                                        }
                                        // Flam double-strike marker
                                        if cell.flam {
                                            let mark = CGRect(x: cellRect.minX + 3, y: cellRect.minY + 3, width: 3, height: cellRect.height - 6)
                                            ctx.fill(Path(roundedRect: mark, cornerRadius: 1), with: .color(Color.white.opacity(0.9)))
                                        }
                                    }
                                }

                                // Subtle row separator
                                var sep = Path()
                                sep.move(to: CGPoint(x: 0, y: y + rowHeight))
                                sep.addLine(to: CGPoint(x: gridWidth, y: y + rowHeight))
                                ctx.stroke(sep, with: .color(Color.white.opacity(0.05)), lineWidth: 1)
                            }

                            // Bar & Beat vertical lines
                            for s in stride(from: 0, through: pattern.stepCount, by: 4) {
                                let x = CGFloat(s) * stepWidth
                                var line = Path()
                                line.move(to: CGPoint(x: x, y: 0))
                                line.addLine(to: CGPoint(x: x, y: totalRowsHeight))
                                ctx.stroke(line, with: .color(s % 16 == 0 ? Color.white.opacity(0.22) : Color.white.opacity(0.08)), lineWidth: s % 16 == 0 ? 1.5 : 1)
                            }
                        }
                        .frame(width: max(gridWidth, 400), height: totalRowsHeight)
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { g in
                                    let step = Int(g.location.x / stepWidth)
                                    let pad = Int(g.location.y / rowHeight)
                                    guard (0..<pattern.stepCount).contains(step), (0..<kit.pads.count).contains(pad) else { return }
                                    engine.selectDrumPad(trackID: track.id, padIndex: pad)

                                    let shiftHeld = NSEvent.modifierFlags.contains(.shift)
                                    let existing = pattern.cell(pad: pad, step: step)

                                    if dragPaintActive == nil {
                                        if shiftHeld {
                                            engine.toggleDrumStepAccent(patternID: patternID, pad: pad, step: step)
                                            dragPaintActive = true
                                            return
                                        }
                                        dragPaintActive = !existing.active
                                    }
                                    guard !shiftHeld, let shouldEnable = dragPaintActive else { return }
                                    if shouldEnable {
                                        let targetCell: DrumStepCell = switch brush {
                                        case .normal: .hit(velocity: 102, accent: false, flam: false)
                                        case .accent: .hit(velocity: 120, accent: true, flam: false)
                                        case .ghost: .hit(velocity: 58, accent: false, flam: false)
                                        case .flam: .hit(velocity: 108, accent: false, flam: true)
                                        }
                                        if existing != targetCell {
                                            engine.editDrumCell(patternID: patternID, pad: pad, step: step, cell: targetCell)
                                            if !existing.active {
                                                engine.liveDrumHit(trackID: track.id, pad: pad, velocity: Float(targetCell.velocity) / 127.0, accent: targetCell.accent, flam: targetCell.flam)
                                            }
                                        }
                                    } else if existing.active {
                                        engine.editDrumCell(patternID: patternID, pad: pad, step: step, cell: .off)
                                    }
                                }
                                .onEnded { _ in dragPaintActive = nil }
                        )
                    }
                }
            }
        }
    }

    private func padHeaderRow(pad: DrumPadConfig, padIndex: Int) -> some View {
        let isSelected = (padIndex == track.selectedPadIndex)
        let color = StudioPalette.color(for: pad.color)

        return HStack(spacing: 6) {
            Button {
                engine.selectDrumPad(trackID: track.id, padIndex: padIndex)
                engine.liveDrumHit(trackID: track.id, pad: padIndex, velocity: 0.9, accent: false, flam: false)
            } label: {
                StudioPadIconView(icon: pad.icon, color: color, size: 13)
            }
            .buttonStyle(.plain)
            .help("\(pad.name) vorhören")

            Text(pad.shortLabel)
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(color)
                .frame(width: 22, alignment: .leading)

            Text(pad.name)
                .font(.system(size: 11, weight: isSelected ? .bold : .medium))
                .foregroundStyle(isSelected ? StudioPalette.textPrimary : StudioPalette.textSecondary)
                .lineLimit(1)

            Spacer(minLength: 2)

            StudioPillButton(title: "M", active: pad.muted, tint: StudioPalette.accentAmber, compact: true) {
                engine.updateDrumPad(trackID: track.id, padIndex: padIndex) { $0.muted.toggle() }
            }
            StudioPillButton(title: "S", active: pad.soloed, tint: Color.yellow, compact: true) {
                engine.updateDrumPad(trackID: track.id, padIndex: padIndex) { $0.soloed.toggle() }
            }
        }
        .padding(.horizontal, 8)
        .frame(width: headerWidth, height: rowHeight)
        .background(isSelected ? color.opacity(0.16) : (padIndex % 2 == 0 ? StudioPalette.bgPanel : StudioPalette.bgPanel.opacity(0.75)))
        .overlay(alignment: .leading) {
            if isSelected {
                Rectangle().fill(color).frame(width: 3)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            engine.selectDrumPad(trackID: track.id, padIndex: padIndex)
        }
    }

    private func velocityAndAccentLane(patternID: UUID, pattern: DrumPatternData) -> some View {
        let padIndex = min(max(0, track.selectedPadIndex), max(0, kit.pads.count - 1))
        let pad = kit.pads[padIndex]
        let padColor = StudioPalette.color(for: pad.color)
        let gridWidth = CGFloat(pattern.stepCount) * stepWidth

        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    StudioPadIconView(icon: pad.icon, color: padColor, size: 11)
                    Text(pad.name)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(StudioPalette.textPrimary)
                        .lineLimit(1)
                }
                Text("VELOCITY & ACCENT")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(StudioPalette.textMuted)
                Text("Ziehen = Velocity · ACC = Indiv. Accent")
                    .font(.system(size: 8.5))
                    .foregroundStyle(StudioPalette.textMuted)
                    .lineLimit(2)
            }
            .padding(.horizontal, 10)
            .frame(width: headerWidth, height: 78, alignment: .leading)
            .background(StudioPalette.bgPanel)

            Divider().background(StudioPalette.borderStrong)

            ScrollView(.horizontal) {
                VStack(spacing: 2) {
                    // Velocity bars (drag to sculpt exact per-step velocity!)
                    Canvas { ctx, size in
                        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(StudioPalette.bgDeep))
                        for s in 0..<pattern.stepCount {
                            let x = CGFloat(s) * stepWidth
                            let cell = pattern.padSteps[padIndex][s]
                            let trackRect = CGRect(x: x + 4, y: 4, width: stepWidth - 8, height: size.height - 8)
                            ctx.fill(Path(roundedRect: trackRect, cornerRadius: 2), with: .color(Color.white.opacity(0.05)))
                            if cell.active {
                                let h = max(3, trackRect.height * CGFloat(cell.velocity) / 127.0)
                                let bar = CGRect(x: trackRect.minX, y: trackRect.maxY - h, width: trackRect.width, height: h)
                                ctx.fill(Path(roundedRect: bar, cornerRadius: 2),
                                         with: .color(cell.accent ? StudioPalette.accentAmber : padColor))
                            }
                        }
                    }
                    .frame(width: max(gridWidth, 400), height: 52)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { g in
                                let step = Int(g.location.x / stepWidth)
                                guard (0..<pattern.stepCount).contains(step) else { return }
                                let frac = 1.0 - max(0, min(1, (g.location.y - 4) / 44.0))
                                let vel = UInt8(max(1, min(127, Int((frac * 127.0).rounded()))))
                                var cell = pattern.cell(pad: padIndex, step: step)
                                cell.active = true
                                cell.velocity = vel
                                engine.editDrumCell(patternID: patternID, pad: padIndex, step: step, cell: cell)
                            }
                    )

                    // Per-Step Individual Accent Toggle Row for Selected Pad
                    HStack(spacing: 0) {
                        ForEach(0..<pattern.stepCount, id: \.self) { s in
                            let cell = pattern.padSteps[padIndex][s]
                            Button {
                                engine.toggleDrumStepAccent(patternID: patternID, pad: padIndex, step: s)
                            } label: {
                                Text("A")
                                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(cell.active && cell.accent ? Color.black : StudioPalette.textMuted)
                                    .frame(width: stepWidth - 4, height: 18)
                                    .background(cell.active && cell.accent ? StudioPalette.accentAmber : Color.white.opacity(0.05))
                                    .clipShape(RoundedRectangle(cornerRadius: 3))
                            }
                            .buttonStyle(.plain)
                            .frame(width: stepWidth)
                        }
                    }
                    .frame(width: max(gridWidth, 400), height: 22, alignment: .leading)
                }
            }
        }
        .frame(height: 78)
        .background(StudioPalette.bgPanel)
    }
}
