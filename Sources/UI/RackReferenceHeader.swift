import SwiftUI
import AppKit
import RedbirdCore

@MainActor struct RackReferenceHeader: View {
    @ObservedObject var engine: AudioEngine
    @ObservedObject private var recentStore = RecentFilesStore.shared
    @Binding var zoomMode: String
    var twoColumns: Binding<Bool>? = nil
    var layoutMode: Binding<String>? = nil
    var isTwoColumnsOverride: Bool? = nil
    @State private var panel: Panel?
    private enum Panel { case library, settings }
    private var isTwoColumns: Bool {
        if let isTwoColumnsOverride { return isTwoColumnsOverride }
        if let layoutMode {
            switch layoutMode.wrappedValue {
            case "two": return true
            case "one": return false
            default: return false
            }
        }
        return twoColumns?.wrappedValue ?? false
    }
    private var currentLayoutMode: String {
        layoutMode?.wrappedValue ?? (twoColumns?.wrappedValue == true ? "two" : "one")
    }
    private var columnButtonIcon: String {
        switch currentLayoutMode {
        case "auto":
            return isTwoColumns ? "rectangle.split.2x1.fill" : "rectangle.split.1x2"
        case "two":
            return "rectangle.split.2x1.fill"
        default:
            return "rectangle.split.1x2"
        }
    }
    private var columnButtonTitle: String {
        switch currentLayoutMode {
        case "auto":
            return isTwoColumns ? "Auto (2 Sp.)" : "Auto (1 Sp.)"
        case "two":
            return "2 Spalten"
        default:
            return "1 Spalte"
        }
    }
    private var activeWidth: CGFloat { RackDesignLayout.canvasWidth(twoColumns: isTwoColumns) }
    private var activeHeight: CGFloat { isTwoColumns ? RackDesignLayout.twoColumnHeaderHeight : RackDesignLayout.headerHeight }
    private var kitTitle: String {
        let names = (2...3).map { engine.drumKitTitle(unit: $0) }
        return names[0] == names[1] ? names[0] : "808: \(names[0]) · 909: \(names[1])"
    }
    private var songMenuItems: [RackPopupItem] {
        var items: [RackPopupItem] = [
            RackPopupItem("Neuer Song") { engine.newSong() },
            RackPopupItem("Song öffnen …") { engine.openSong() },
            RackPopupItem("Sichern") { engine.saveSong(saveAs: false) },
            RackPopupItem("Sichern unter …") { engine.saveSong(saveAs: true) }
        ]
        
        if engine.audioUnitHost == nil {
            items.append(RackPopupItem("Audio exportieren …") { engine.showsAudioExport = true })
        }

        let recents = recentStore.items
        if !recents.isEmpty {
            items.append(RackPopupItem("── ZULETZT GEÖFFNET ──") {})
            for recent in recents.prefix(15) {
                items.append(RackPopupItem(recent.displayTitle, id: recent.id) {
                    engine.openRecent(recent)
                })
            }
            items.append(RackPopupItem("Verlauf leeren", id: "clear_recents") {
                recentStore.clearRecents()
            })
        }
        
        items.append(RackPopupItem("── MITGELIEFERTE SONGS ──") {})
        for song in FactorySongPreset.allCases {
            items.append(RackPopupItem(song.title, id: "factory_\(song.rawValue)") {
                engine.openFactorySong(song)
            })
        }
        
        return items
    }
    var body: some View {
        RackColumnsLayout(twoColumns: isTwoColumns) {
            HStack(spacing: 8) {
                primaryControls
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 24)
            .frame(width: RackDesignLayout.width, height: 36)

            HStack(spacing: 8) {
                RackReferenceTransport(engine: engine, clock: engine.clock, compact: true)
                Spacer(minLength: 6)
                zoomAndLayoutControls
            }
            .padding(.horizontal, 24)
            .frame(width: RackDesignLayout.width, height: 36)
        }
        .frame(width: activeWidth, height: activeHeight)
        .transaction { $0.animation = nil }
        .buttonStyle(RackButtonStyle()).foregroundStyle(Color(white: 0.88))
        .background(RackDesign.chassisGradient)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 0) {
                Rectangle().fill(Color.black).frame(height: 1.5)
                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.8)
            }
        }
        .overlay(alignment: .topLeading) {
            VStack(spacing: 0) {
                RackMIDILearnActiveStatus()
                if panel == .library {
                    RackPresetBrowser(engine: engine, close: { panel = nil })
                } else if panel == .settings {
                    VStack(spacing: 0) {
                        HStack {
                            Text("Einstellungen").font(.headline)
                            Spacer()
                            Text("Änderungen werden dauerhaft gespeichert").foregroundStyle(.secondary)
                            Button { panel = nil } label: { Image(systemName: "xmark") }.accessibilityLabel("Einstellungen schließen")
                        }.padding(12)
                        SettingsView(store: .shared, audioUnit: engine.audioUnitHost).frame(height: 415)
                    }.background(RackDesign.graphite)
                }
            }.frame(width: 1428).modifier(RackPanelSurface()).offset(x: 24, y: activeHeight)
        }
    }

    @ViewBuilder private var primaryControls: some View {
        HStack(spacing: 8) {
            RedbirdEmblemView(size: 28, glow: true)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 2) {
                    Text("RED").foregroundColor(Color(white: 0.90))
                    Text("BIRD").foregroundColor(RackDesign.red)
                }
                .font(.system(size: 18, weight: .black, design: .monospaced))
                .tracking(1.4)
                .shadow(color: Color.black.opacity(0.9), radius: 1, y: 1)
                
                Text("VIRTUAL SYNTH")
                    .font(.system(size: 7.0, weight: .bold, design: .monospaced))
                    .tracking(1.8)
                    .foregroundColor(RackDesign.amber.opacity(0.85))
            }
        }
        .frame(width: 196, alignment: .leading)
        
        RackPopupMenu(engine.documentTitle, width: 180, items: songMenuItems).accessibilityLabel("Songmenü")
        Button("Öffnen") { engine.openSong() }.frame(width: 68).accessibilityLabel("Song öffnen")
        Button("Sichern") { engine.saveSong(saveAs: false) }.frame(width: 68).accessibilityLabel("Song sichern")
        HStack(spacing: 2) {
            Button { advanceKit(-1) } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Vorheriges Klangset")
            Button { toggle(.library) } label: { Text(engine.isLoadingBuiltinMod ? "Wird geladen …" : kitTitle).lineLimit(1).frame(width: 145) }.accessibilityLabel("Presetbrowser")
            Button { advanceKit(1) } label: { Image(systemName: "chevron.right") }.accessibilityLabel("Nächstes Klangset")
        }.disabled(engine.isLoadingBuiltinMod)
        Button { toggle(.library) } label: { Label(KitReviewStore.isReviewBuild ? "Sets prüfen" : "Bibliothek", systemImage: "star").fixedSize() }.frame(width: 108)
        Button("Einstellungen") { toggle(.settings) }.frame(width: 102)
        RackMIDILearnToolbarButton().frame(width: 88)
        
        HStack(spacing: 4) {
            ForEach(0..<16, id: \.self) { step in
                PlaybackLED(
                    playback: engine.playbackIndicators[0],
                    step: step,
                    color: step % 4 == 0 ? .red : (step % 2 == 0 ? .orange : .yellow),
                    diameter: 5.5
                )
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(Color(red: 0.05, green: 0.05, blue: 0.06))
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.black, lineWidth: 1.2))
        .help("16-Step Sequencer Aktivitätsanzeige")
    }

    private var zoomMenuTitle: String {
        switch zoomMode {
        case "fit": return "Einpassen"
        case "width": return "Breite"
        case "0.85": return "85 %"
        case "1.0": return "100 %"
        case "1.5": return "150 %"
        case "2.0": return "200 %"
        default:
            if let val = Double(zoomMode) {
                return "\(Int((val * 100).rounded())) %"
            }
            return "Zoom"
        }
    }

    @ViewBuilder private var zoomAndLayoutControls: some View {
        HStack(spacing: 6) {
            if layoutMode != nil || twoColumns != nil {
                Button {
                    if let layoutMode {
                        switch layoutMode.wrappedValue {
                        case "auto":
                            layoutMode.wrappedValue = "two"
                        case "two":
                            layoutMode.wrappedValue = "one"
                        default:
                            layoutMode.wrappedValue = "auto"
                        }
                    } else if let twoColumns {
                        twoColumns.wrappedValue.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: columnButtonIcon)
                        Text(columnButtonTitle)
                    }
                }
                .buttonStyle(RackButtonStyle(selected: isTwoColumns, tint: RackDesign.amber, compact: true))
                .accessibilityLabel("Spaltenlayout umschalten")
                .help("Zwischen Auto-Responsiv, 2-Spalten- und 1-Spalten-Ansicht wechseln")
                .contextMenu {
                    Button("Auto (Responsive)") {
                        if let layoutMode { layoutMode.wrappedValue = "auto" }
                    }
                    Button("2 Spalten erzwingen") {
                        if let layoutMode { layoutMode.wrappedValue = "two" }
                        else if let twoColumns { twoColumns.wrappedValue = true }
                    }
                    Button("1 Spalte erzwingen") {
                        if let layoutMode { layoutMode.wrappedValue = "one" }
                        else if let twoColumns { twoColumns.wrappedValue = false }
                    }
                }
            }
            RackPopupMenu(
                zoomMenuTitle,
                width: 96,
                items: [
                    RackPopupItem("Einpassen (optimal)", id: "zoom_fit") { zoomMode = "fit" },
                    RackPopupItem("Fensterbreite", id: "zoom_width") { zoomMode = "width" },
                    RackPopupItem("100 % (1×)", id: "zoom_1") { zoomMode = "1.0" },
                    RackPopupItem("85 % (0,85×)", id: "zoom_085") { zoomMode = "0.85" },
                    RackPopupItem("150 % (1,5×)", id: "zoom_15") { zoomMode = "1.5" },
                    RackPopupItem("200 % (2×)", id: "zoom_2") { zoomMode = "2.0" }
                ]
            )
            .accessibilityLabel("Zoom-Modus")
            .help("Ansichtsskalierung auswählen")
        }
    }
    private func toggle(_ next: Panel) { panel = panel == next ? nil : next }
    private func advanceKit(_ direction: Int) {
        guard !engine.isLoadingBuiltinMod else { return }
        let presets = BuiltinModCatalog.presets
        let current = engine.builtinModID(unit: 2).flatMap { id in presets.firstIndex { $0.id == id } }.map { $0 + 1 } ?? 0
        let next = (current + direction + presets.count + 1) % (presets.count + 1)
        engine.openBuiltinMod(next == 0 ? nil : presets[next - 1], unit: nil)
    }
}

@MainActor private struct RackReferenceTransport: View {
    let engine: AudioEngine
    @ObservedObject var clock: SequencerClock
    var compact: Bool = false
    var body: some View {
        HStack(spacing: compact ? 10 : 20) {
            HStack(spacing: 4) {
                Button { engine.rewind() } label: { Image(systemName: "backward.end.fill").frame(width: compact ? 38 : 52) }.accessibilityLabel("Zurück zum Anfang")
                Button { engine.startPlayback() } label: { Image(systemName: "play.fill").frame(width: compact ? 38 : 52) }.accessibilityLabel("Wiedergabe starten").buttonStyle(RackButtonStyle(selected: clock.isPlaying, tint: RackDesign.amber))
                Button { engine.stopPlayback() } label: { Image(systemName: "stop.fill").frame(width: compact ? 38 : 52) }.accessibilityLabel("Wiedergabe stoppen")
                RackRecordButton(engine: engine)
            }
            // BPM Potentiometer Control
            HStack(spacing: 6) {
                Text("Tempo").foregroundStyle(Color(white: 0.6))
                RackPotentiometer(
                    value: clock.bpmPotentiometerBinding,
                    defaultValue: SequencerClock.defaultNormalizedBPM,
                    diameter: 24,
                    tint: RackDesign.amber,
                    tooltip: { _ in "\(String(format: "%.1f", clock.bpm)) BPM" },
                    accessibilityLabel: "Tempo",
                    accessibilityValue: "\(String(format: "%.1f", clock.bpm)) BPM"
                ) { direction in
                    let step = NSEvent.modifierFlags.contains(.shift) ? 0.1 : 1.0
                    clock.bpm = max(20.0, min(240.0, clock.bpm + Double(direction) * step))
                }
                HStack(spacing: 4) {
                    RackTempoInput(engine: engine, bpm: $clock.bpm).frame(width: 52)
                    Text("BPM").font(.system(size: 10.5, weight: .bold, design: .monospaced)).foregroundStyle(RackDesign.amber.opacity(0.85))
                }
                .font(.system(size: 12.5, design: .monospaced))
                .frame(width: 94, height: 24)
                .background(Color(red: 0.05, green: 0.05, blue: 0.06))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.black, lineWidth: 1.2))
                .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color.white.opacity(0.08), lineWidth: 0.8).padding(1))
            }
            .midiLearnParameter(.tempo)
            .help("Tempo / BPM: Potentiometer drehen · Umschalt: Feinabstimmung · Doppelklick: 120 BPM · Klicken zum Eintippen")
            
            // Swing / Shuffle Potentiometer Control
            HStack(spacing: 6) {
                Text("Shuffle").foregroundStyle(Color(white: 0.6))
                RackPotentiometer(
                    value: clock.shufflePotentiometerBinding,
                    defaultValue: 0.0,
                    diameter: 24,
                    tint: RackDesign.amber,
                    tooltip: { _ in "\(Int((clock.shuffle * 100).rounded())) %" },
                    accessibilityLabel: "Shuffle",
                    accessibilityValue: "\(Int((clock.shuffle * 100).rounded())) Prozent"
                ) { direction in
                    let step: Float = NSEvent.modifierFlags.contains(.shift) ? 0.005 : 0.01
                    clock.shuffle = max(0.0, min(1.0, clock.shuffle + Float(direction) * step))
                }
                HStack(spacing: 3) {
                    TextField("Shuffle", value: Binding(get: { Int((clock.shuffle * 100).rounded()) }, set: { clock.shuffle = Float(max(0, min(100, $0))) / 100 }), format: .number)
                        .textFieldStyle(.plain)
                        .frame(width: 26)
                        .multilineTextAlignment(.trailing)
                        .accessibilityLabel("Shuffle in Prozent")
                    Text("%").foregroundStyle(RackDesign.amber.opacity(0.85))
                }
                .frame(width: 60, height: 24)
                .background(Color(red: 0.05, green: 0.05, blue: 0.06))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.black, lineWidth: 1.2))
                .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color.white.opacity(0.08), lineWidth: 0.8).padding(1))
            }
            .font(.system(size: 11.5))
            .midiLearnParameter(.shuffle)
            .help("Shuffle / Swing: Potentiometer drehen · Umschalt: Feinabstimmung · Doppelklick: 0 % · Klicken zum Eintippen")
            
            HStack(spacing: 6) {
                Text("Takt").foregroundStyle(Color(white: 0.6))
                Text(String(format: "%03d", clock.songBar))
                    .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(RackDesign.amber)
                    .frame(width: compact ? 64 : 92, height: 24)
                    .background(Color(red: 0.05, green: 0.05, blue: 0.06))
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.black, lineWidth: 1.2))
                    .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color.white.opacity(0.08), lineWidth: 0.8).padding(1))
            }
            RackReferenceMIDIStatus(compact: compact)
            if !compact {
                Spacer()
            }
            Button("Panic") { MIDIManager.shared.panic() }.frame(width: compact ? 58 : 78)
        }.font(.system(size: compact ? 11 : 12))
    }
}

@MainActor private struct RackReferenceMIDIStatus: View {
    var compact: Bool = false
    @ObservedObject private var manager = MIDIManager.shared
    @ObservedObject private var settings = SettingsStore.shared
    @Environment(\.computerKeyboardAvailable) private var computerKeyboard
    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(settings.profile.midi.enabled && manager.connectedSourceName != nil ? Color.green : Color(white: 0.35)).frame(width: 8, height: 8)
            Text(settings.profile.midi.enabled ? manager.connectedSourceName ?? (computerKeyboard ? "Tastatur aktiv" : "Kein MIDI-Gerät") : (computerKeyboard ? "Tastatur aktiv" : "MIDI aus")).lineLimit(1)
            Text(computerKeyboard && (!settings.profile.midi.enabled || manager.connectedSourceName == nil) ? ["Synth 1","Synth 2","Drum 1","Drum 2"][settings.profile.midi.noteTarget] : settings.profile.midiChannel == 0 ? "Alle Kanäle" : "Kanal \(settings.profile.midiChannel)").foregroundStyle(.gray).lineLimit(1)
        }.font(.system(size: 10.5)).padding(.horizontal, 8).frame(width: compact ? 196 : 250, height: 24).background(Color.black.opacity(0.5)).clipShape(RoundedRectangle(cornerRadius: 3))
    }
}
