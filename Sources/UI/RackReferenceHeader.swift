import SwiftUI
import AppKit
import RedbirdCore

@MainActor struct RackReferenceHeader: View {
    @ObservedObject var engine: AudioEngine
    @Binding var zoomMode: String
    @State private var panel: Panel?
    private enum Panel { case library, settings }
    private var kitTitle: String {
        let names = (2...3).map { engine.builtinModID(unit: $0).flatMap(BuiltinModCatalog.preset)?.name ?? "Werkssamples" }
        return names[0] == names[1] ? names[0] : "808: \(names[0]) · 909: \(names[1])"
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                (Text("RED").foregroundColor(Color(white: 0.79)) + Text("BIRD").foregroundColor(RackDesign.orange))
                    .font(.system(size: 27, weight: .heavy, design: .monospaced)).tracking(-0.7).frame(width: 238, alignment: .leading)
                RackPopupMenu(engine.documentTitle, width: 180, items: [RackPopupItem("Song öffnen …") { engine.openSong() }, RackPopupItem("Sichern unter …") { engine.saveSong(saveAs: true) }] + FactorySongPreset.allCases.map { song in RackPopupItem(song.title) { engine.openFactorySong(song) } }).accessibilityLabel("Songmenü")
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
                Spacer(minLength: 0)
                HStack(spacing: 2) {
                    Button("Breite") { zoomMode = "width" }.buttonStyle(RackButtonStyle(selected: zoomMode == "width", tint: RackDesign.cyan, compact: true))
                    ForEach(["1.0", "1.5", "2.0"], id: \.self) { mode in
                        Button(mode == "1.0" ? "1×" : mode == "1.5" ? "1,5×" : "2×") { zoomMode = mode }
                            .buttonStyle(RackButtonStyle(selected: zoomMode == mode, tint: RackDesign.cyan, compact: true))
                    }
                    Button { zoomMode = "fit" } label: { Image(systemName: "arrow.down.right.and.arrow.up.left") }
                        .buttonStyle(RackButtonStyle(selected: zoomMode == "fit", tint: RackDesign.cyan, compact: true)).help("Gesamten Entwurf einpassen")
                }
                Button { NSApp.keyWindow?.toggleFullScreen(nil) } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }.accessibilityLabel("Vollbild")
            }.frame(height: 50)
            RackReferenceTransport(engine: engine, clock: engine.clock).frame(height: 44)
        }.padding(.horizontal, 24).padding(.bottom, 6).frame(width: RackDesignLayout.width, height: RackDesignLayout.headerHeight)
            .buttonStyle(RackButtonStyle()).foregroundStyle(Color(white: 0.85))
            .background(LinearGradient(colors: [Color(red: 0.18, green: 0.2, blue: 0.21), Color(red: 0.1, green: 0.12, blue: 0.13)], startPoint: .top, endPoint: .bottom))
            .overlay(alignment: .bottom) { Rectangle().fill(Color.black).frame(height: 2) }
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
                            ScrollView { SettingsView(store: .shared) }.frame(height: 340)
                        }.background(RackDesign.graphite)
                    }
                }.frame(width: 1428).modifier(RackPanelSurface()).offset(x: 24, y: RackDesignLayout.headerHeight)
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
    var body: some View {
        HStack(spacing: 20) {
            HStack(spacing: 5) {
                Button { engine.rewind() } label: { Image(systemName: "backward.end.fill").frame(width: 52) }.accessibilityLabel("Zurück zum Anfang")
                Button { engine.startPlayback() } label: { Image(systemName: "play.fill").frame(width: 52) }.accessibilityLabel("Wiedergabe starten").buttonStyle(RackButtonStyle(selected: clock.isPlaying, tint: RackDesign.cyan))
                Button { engine.stopPlayback() } label: { Image(systemName: "stop.fill").frame(width: 52) }.accessibilityLabel("Wiedergabe stoppen")
                RackRecordButton(engine: engine)
            }
            HStack(spacing: 5) {
                RackTempoInput(engine: engine, bpm: $clock.bpm).frame(width: 62)
                Text("BPM")
            }.font(.system(size: 14, design: .monospaced)).frame(width: 154, height: 30).background(Color.black.opacity(0.5)).overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.black)).midiLearnParameter(.tempo)
            HStack(spacing: 12) {
                Text("Shuffle").foregroundStyle(.gray)
                HStack(spacing: 4) {
                    TextField("Shuffle", value: Binding(get: { Int((clock.shuffle * 100).rounded()) }, set: { clock.shuffle = Float(max(0, min(100, $0))) / 100 }), format: .number).textFieldStyle(.plain).frame(width: 26).accessibilityLabel("Shuffle in Prozent")
                    Text("%")
                }.frame(width: 90, height: 28).background(Color.black.opacity(0.5)).midiLearnParameter(.shuffle)
            }.font(.system(size: 12))
            HStack(spacing: 10) {
                Text("Takt").foregroundStyle(.gray)
                Text(String(format: "%03d", clock.songBar)).font(.system(size: 14, design: .monospaced)).frame(width: 100, height: 29).background(Color.black.opacity(0.5))
            }
            RackReferenceMIDIStatus()
            Spacer()
            Button("Panic") { MIDIManager.shared.panic() }.frame(width: 78)
        }.font(.system(size: 12))
    }
}

@MainActor private struct RackReferenceMIDIStatus: View {
    @ObservedObject private var manager = MIDIManager.shared
    @ObservedObject private var settings = SettingsStore.shared
    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(settings.profile.midi.enabled && manager.connectedSourceName != nil ? Color.green : Color(white: 0.35)).frame(width: 10, height: 10)
            Text(settings.profile.midi.enabled ? manager.connectedSourceName ?? "Kein MIDI-Gerät" : "MIDI aus").lineLimit(1)
            Text(settings.profile.midiChannel == 0 ? "Alle Kanäle" : "Kanal \(settings.profile.midiChannel)").foregroundStyle(.gray)
        }.font(.system(size: 11)).padding(.horizontal, 12).frame(width: 260, height: 30).background(Color.black.opacity(0.5)).clipShape(RoundedRectangle(cornerRadius: 3))
    }
}
