import SwiftUI
import AppKit
import RedbirdCore

/// Workspace controls remain at screen size; audio controls keep their isolated observers.
@MainActor struct RackWorkspaceHeader: View {
    @ObservedObject var engine: AudioEngine
    @Binding var zoomMode: String
    @State private var panel: Panel?
    private enum Panel { case presets, settings }
    private var kitTitle: String {
        let names = (2...3).map { unit in
            engine.drumKitTitle(unit: unit)
        }
        return names[0] == names[1] ? names[0] : "808: \(names[0]) · 909: \(names[1])"
    }
    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        (Text("RED").foregroundColor(Color(white: 0.8)) + Text("BIRD").foregroundColor(RackDesign.orange))
                            .font(.system(size: 18, weight: .heavy, design: .rounded)).padding(.trailing, 4)
                        Text(engine.documentTitle).lineLimit(1).frame(width: 112, alignment: .leading)
                            .padding(.horizontal, 10).frame(height: 30).background(Color.black.opacity(0.3)).clipShape(RoundedRectangle(cornerRadius: 4))
                        Button { engine.openSong() } label: { Image(systemName: "folder") }.accessibilityLabel("Song öffnen").help("Song öffnen")
                        Menu("Sichern") {
                            Button("Song sichern") { engine.saveSong(saveAs: false) }
                            Button("Sichern unter …") { engine.saveSong(saveAs: true) }
                            if engine.audioUnitHost == nil {
                                Button("Audio exportieren …") { engine.showsAudioExport = true }
                            }
                        }.menuStyle(.borderlessButton).fixedSize().padding(7).background(Color.white.opacity(0.08)).clipShape(RoundedRectangle(cornerRadius: 4))
                        Button { advanceKit(-1) } label: { Image(systemName: "chevron.left") }.help("Vorheriges Drum-Klangset für beide Maschinen").disabled(engine.isLoadingBuiltinMod)
                        Button { panel = panel == .presets ? nil : .presets } label: {
                            Text(engine.isLoadingBuiltinMod ? "Wird geladen …" : kitTitle).lineLimit(1).frame(width: 145)
                        }.accessibilityLabel("Presetbrowser").help("Drum-Klangsets, Songs und eigene Presets")
                        Button { advanceKit(1) } label: { Image(systemName: "chevron.right") }.help("Nächstes Drum-Klangset für beide Maschinen").disabled(engine.isLoadingBuiltinMod)
                        Button { panel = panel == .presets ? nil : .presets } label: { Image(systemName: "star") }
                            .buttonStyle(RackButtonStyle(selected: panel == .presets))
                            .accessibilityLabel("Bibliothek").help("Bibliothek und Favoriten")
                        Spacer(minLength: 4)
                        Button { panel = panel == .settings ? nil : .settings } label: { Image(systemName: "gearshape") }
                            .buttonStyle(RackButtonStyle(selected: panel == .settings))
                            .accessibilityLabel("Einstellungen").help("Einstellungen")
                        Picker("Ansicht", selection: $zoomMode) {
                            Text("Breite").tag("fit"); Text("1×").tag("1.0"); Text("1,5×").tag("1.5"); Text("2×").tag("2.0")
                        }.labelsHidden().frame(width: 75).help("Rack-Zoom")
                        Button { NSApp.keyWindow?.toggleFullScreen(nil) } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }.help("Vollbild")
                    }
                    HStack(spacing: 10) {
                        RackWorkspaceTransport(engine: engine, clock: engine.clock)
                        RackMIDILearnToolbarButton()
                    }
                }.frame(minWidth: 940).padding(.horizontal, 14).padding(.vertical, 10)
                    .buttonStyle(RackButtonStyle()).font(.system(size: 12, weight: .medium))
            }
            RackMIDILearnActiveStatus()
            if panel == .presets {
                RackPresetBrowser(engine: engine, close: { panel = nil })
            } else if panel == .settings {
                VStack(spacing: 0) {
                    HStack {
                        Label("Einstellungen", systemImage: "gearshape").font(.headline)
                        Text("Änderungen werden dauerhaft gespeichert").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button { panel = nil } label: { Image(systemName: "xmark") }.accessibilityLabel("Einstellungen schließen")
                    }.padding(12)
                    SettingsView(store: .shared, audioUnit: engine.audioUnitHost).frame(height: 415)
                }.background(Color(white: 0.16))
            }
            Divider()
        }.background(Color(white: 0.10)).foregroundStyle(.white).preferredColorScheme(.dark)
    }
    private func advanceKit(_ direction: Int) {
        guard !engine.isLoadingBuiltinMod else { return }
        let presets = BuiltinModCatalog.presets
        let current = engine.builtinModID(unit: 2).flatMap { id in presets.firstIndex { $0.id == id } }.map { $0 + 1 } ?? 0
        let next = (current + direction + presets.count + 1) % (presets.count + 1)
        engine.openBuiltinMod(next == 0 ? nil : presets[next - 1], unit: nil)
    }
}

@MainActor struct RackPresetBrowser: View {
    @ObservedObject var engine: AudioEngine
    let close: () -> Void
    @StateObject private var favorites = PresetFavoritesStore()
    @State private var search = ""
    @State private var category = KitReviewStore.isReviewBuild ? "Set-Auswahl" : "Drum-Klangsets"
    @State private var target = -1
    private var categories: [String] { (KitReviewStore.isReviewBuild ? ["Set-Auswahl"] : []) + ["Drum-Klangsets", "Favoriten", "Songs", "Eigene Presets"] }
    private var unit: Int? { target < 0 ? nil : target }
    private var filtered: [BuiltinModPreset] {
        BuiltinModCatalog.presets.filter {
            (search.isEmpty || $0.name.localizedStandardContains(search)) &&
            (category != "Favoriten" || favorites.contains($0.id))
        }
    }
    private var showsOriginal: Bool {
        (search.isEmpty || "Werkssamples".localizedStandardContains(search)) &&
        (category != "Favoriten" || favorites.contains(PresetFavoritesStore.originalID))
    }
    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text("BIBLIOTHEK").font(.caption.bold()).foregroundStyle(.secondary).padding(.bottom, 4)
                ForEach(categories, id: \.self) { item in
                    Button { category = item } label: {
                        Text(item).frame(maxWidth: .infinity, alignment: .leading).padding(9)
                            .background(category == item ? Color.orange.opacity(0.20) : .clear)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }.buttonStyle(.plain)
                }
                Spacer()
                Text("\(BuiltinModCatalog.presets.count) interne Klangsets").font(.caption).foregroundStyle(.secondary)
            }.padding(14).frame(width: 180)
            Divider()
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(category).font(.headline)
                    Spacer()
                    Button { close() } label: { Image(systemName: "xmark") }.accessibilityLabel("Presetbrowser schließen")
                }
                if category == "Drum-Klangsets" || category == "Favoriten" {
                    HStack {
                        TextField("Klangsets suchen …", text: $search).textFieldStyle(.roundedBorder).accessibilityLabel("Klangsets suchen")
                        Picker("Ziel", selection: $target) {
                            Text("808 + 909").tag(-1)
                            Text("Drum 1").tag(2)
                            Text("Drum 2").tag(3)
                        }.frame(width: 170)
                    }
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), alignment: .leading)], alignment: .leading, spacing: 6) {
                            if showsOriginal { kitButton(nil) }
                            ForEach(filtered) { kitButton($0) }
                        }
                        if filtered.isEmpty && !showsOriginal {
                            Text(category == "Favoriten" && search.isEmpty ? "Noch keine Favoriten. Markiere Klangsets mit dem Stern." : "Keine passenden Klangsets").foregroundStyle(.secondary).padding()
                        }
                    }
                    Text("Klangset-Wechsel hält die Wiedergabe an. Patterns und Reglerwerte bleiben erhalten.").font(.caption).foregroundStyle(.secondary)
                } else if category == "Set-Auswahl" {
                    KitReviewPanel(engine: engine)
                } else if category == "Songs" {
                    ForEach(FactorySongPreset.allCases) { preset in
                        Button(preset.title) { engine.openFactorySong(preset) }
                    }
                    Text("Songs laden auch Patterns, Tempo und Instrumente.").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                } else {
                    Text("Rack-Klang oder den Klang eines einzelnen Instruments laden und sichern.").foregroundStyle(.secondary)
                    HStack {
                        Picker("Instrument", selection: $target) {
                            Text("Ganzes Rack").tag(-1)
                            Text("Synth 1").tag(0); Text("Synth 2").tag(1)
                            Text("Drum 1").tag(2); Text("Drum 2").tag(3)
                        }.frame(width: 250)
                        Button("Laden …") { engine.openSoundPreset(unit: unit) }
                        Button("Sichern …") { engine.saveSoundPreset(unit: unit) }
                        if engine.audioUnitHost == nil && engine.soundEngineBackend == .cxxDirect {
                            Button("Drumkit-Editor …") { engine.showsDrumKitEditor = true }
                        }
                    }
                    Text("Dateiformat: .rb338preset · Patterns und Tempo werden nicht ersetzt.").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                }
            }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
        }.frame(height: category == "Set-Auswahl" ? 520 : 310).background(Color(white: 0.16))
            .onChange(of: category) { _ in target = -1 }
    }
    private func kitButton(_ preset: BuiltinModPreset?) -> some View {
        let selected = (unit.map { [$0] } ?? [2, 3]).allSatisfy { engine.builtinModID(unit: $0) == preset?.id }
        let id = preset?.id ?? PresetFavoritesStore.originalID
        let name = preset?.name ?? "Werkssamples"
        let favorite = favorites.contains(id)
        return HStack(spacing: 0) {
            Button { engine.openBuiltinMod(preset, unit: unit) } label: {
                HStack {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? Color.orange : Color.gray)
                    Text(name).lineLimit(1)
                    Spacer(minLength: 0)
                }.padding(8).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(engine.isLoadingBuiltinMod)
            Button { favorites.toggle(id) } label: {
                Image(systemName: favorite ? "star.fill" : "star")
                    .foregroundStyle(favorite ? Color.orange : Color.gray)
                    .frame(width: 30, height: 30).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityLabel("\(name): Favorit")
                .accessibilityValue(favorite ? "markiert" : "nicht markiert")
                .help(favorite ? "Aus Favoriten entfernen" : "Als Favorit markieren")
        }.background(selected ? Color.orange.opacity(0.12) : Color(white: 0.20))
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }
}
