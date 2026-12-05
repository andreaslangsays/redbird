import RedbirdCore
import SwiftUI

/// Left DAW sidebar showing all dynamic tracks with "+ Spur" picker,
/// Mute/Solo/Rec-Arm, compact volume & pan, live peak meters, and reordering.
@MainActor struct StudioTrackListView: View {
    @ObservedObject var engine: StudioAudioEngine
    @State private var renamingTrackID: UUID?
    @State private var renameDraft: String = ""

    var body: some View {
        VStack(spacing: 0) {
            sidebarHeader
            Divider().background(StudioPalette.border)
            ScrollView(.vertical) {
                LazyVStack(spacing: 3) {
                    ForEach(Array(engine.project.tracks.enumerated()), id: \.element.id) { index, track in
                        trackRow(track: track, index: index)
                    }
                }
                .padding(6)
            }
            if engine.project.tracks.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "waveform.path.badge.plus")
                        .font(.system(size: 26))
                        .foregroundStyle(StudioPalette.textMuted)
                    Text("Keine Spuren")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(StudioPalette.textSecondary)
                    Text("Klicke oben auf „+ Spur“, um Synths oder Drum Machines hinzuzufügen.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(StudioPalette.textMuted)
                        .multilineTextAlignment(.center)
                }
                .padding(16)
                Spacer()
            }
        }
        .background(Color.clear)
    }

    private var sidebarHeader: some View {
        HStack(spacing: 6) {
            Text("SPUREN")
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .foregroundStyle(RackDesign.amber)
            Text("\(engine.project.tracks.count)/\(StudioProjectDocument.maxTrackCount)")
                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                .foregroundStyle(StudioPalette.textMuted)
            Spacer()
            Menu {
                Section("Synthesizer") {
                    ForEach(SynthEngineKind.allCases) { kind in
                        Button {
                            engine.addSynthTrack(engine: kind)
                        } label: {
                            Label(kind.title, systemImage: "pianokeys")
                        }
                    }
                }
                Section("Drum Machine (Unified)") {
                    Button {
                        engine.addDrumTrack(kit: .classic909(), name: "Drums 909")
                    } label: {
                        Label("Classic 909 Kit", systemImage: "square.grid.3x3.fill")
                    }
                    Button {
                        engine.addDrumTrack(kit: .classic808(), name: "Drums 808")
                    } label: {
                        Label("Classic 808 Kit", systemImage: "square.grid.3x3.fill")
                    }
                    Button {
                        engine.addDrumTrack(kit: .linnDrum(era: 1), name: "LinnDrum 1982")
                    } label: {
                        Label("Linn 1982 (LinnDrum)", systemImage: "cpu")
                    }
                    Button {
                        engine.addDrumTrack(kit: .linnDrum(era: 0), name: "Linn LM-1")
                    } label: {
                        Label("Linn 1980 (LM-1)", systemImage: "cpu")
                    }
                    Button {
                        engine.addDrumTrack(kit: .linnDrum(era: 2), name: "Linn 9000")
                    } label: {
                        Label("Linn 1984 (Linn 9000)", systemImage: "cpu")
                    }
                    Menu("Vintage Sound Packs (\(BuiltinModCatalog.presets.count))") {
                        ForEach(BuiltinModCatalog.presets) { preset in
                            Button(preset.name) {
                                let kit = UnifiedDrumKit.builtinPack(packID: preset.id, name: preset.name)
                                engine.addDrumTrack(kit: kit, name: preset.name)
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "plus")
                    Text("SPUR")
                }
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.black)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 3.5)
                        .fill(LinearGradient(colors: [RackDesign.amber, RackDesign.orange], startPoint: .top, endPoint: .bottom))
                )
                .overlay(RoundedRectangle(cornerRadius: 3.5).strokeBorder(Color.black, lineWidth: 1.1))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .disabled(engine.project.tracks.count >= StudioProjectDocument.maxTrackCount)
            .help("Neue Synth- oder Drum-Machine-Spur hinzufügen")
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(RackDesign.chassisGradient)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.black).frame(height: 1.2)
        }
    }

    @ViewBuilder
    private func trackRow(track: StudioTrack, index: Int) -> some View {
        let isSelected = engine.selectedTrackID == track.id
        let tint = StudioPalette.color(for: track.color)
        let subtitle: String = {
            switch track.instrument {
            case let .synth(cfg): return cfg.engine.title
            case let .drums(kit): return "\(kit.name) · \(kit.pads.count) Pads"
            }
        }()

        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(tint)
                    .frame(width: 4, height: 28)

                Image(systemName: track.kind == .drums ? "square.grid.3x3.fill" : "pianokeys")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 18)

                VStack(alignment: .leading, spacing: 1) {
                    if renamingTrackID == track.id {
                        TextField("Spurname", text: $renameDraft, onCommit: {
                            engine.renameTrack(id: track.id, name: renameDraft)
                            renamingTrackID = nil
                        })
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(StudioPalette.textPrimary)
                        .padding(.horizontal, 4)
                        .background(Color.black.opacity(0.4))
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                    } else {
                        Text(track.name)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(StudioPalette.textPrimary)
                            .lineLimit(1)
                            .onTapGesture(count: 2) {
                                renameDraft = track.name
                                renamingTrackID = track.id
                            }
                    }
                    Text(subtitle)
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .foregroundStyle(StudioPalette.textMuted)
                        .lineLimit(1)
                }

                Spacer(minLength: 2)

                HStack(spacing: 3) {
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
            }

            // Compact Classic hardware fader + live level meter
            HStack(spacing: 6) {
                StudioCompactHorizontalFader(
                    value: Binding(
                        get: { track.mixer.volume },
                        set: { v in engine.updateTrackMixer(trackID: track.id) { $0.volume = v } }
                    ),
                    defaultValue: 0.80,
                    tint: tint
                )

                StudioLevelMeter(level: engine.trackPeaks[track.id] ?? 0, horizontal: true)
                    .frame(width: 46, height: 6)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(isSelected ? RackDesign.graphite : RackDesign.darkChassisDeep.opacity(0.92))
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .stroke(isSelected ? RackDesign.amber.opacity(0.85) : Color.black.opacity(0.92), lineWidth: isSelected ? 1.3 : 1.1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .stroke(Color.white.opacity(isSelected ? 0.14 : 0.06), lineWidth: 0.6)
                .padding(0.8)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            engine.selectedTrackID = track.id
        }
        .contextMenu {
            Button("Umbenennen") {
                renameDraft = track.name
                renamingTrackID = track.id
            }
            Menu("Farbe") {
                ForEach(StudioTrackColor.allCases) { color in
                    Button(color.rawValue.capitalized) {
                        engine.setTrackColor(id: track.id, color: color)
                    }
                }
            }
            Divider()
            Button("Duplizieren") { engine.duplicateTrack(id: track.id) }
            if index > 0 {
                Button("Nach oben verschieben") { engine.moveTrack(from: index, to: index - 1) }
            }
            if index < engine.project.tracks.count - 1 {
                Button("Nach unten verschieben") { engine.moveTrack(from: index, to: index + 1) }
            }
            Divider()
            Button("Spur löschen", role: .destructive) { engine.deleteTrack(id: track.id) }
        }
    }
}
