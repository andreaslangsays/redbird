import SwiftUI
import AppKit
import UniformTypeIdentifiers
import RedbirdCore

@MainActor struct PresetCommands: Commands {
    @FocusedValue(\.audioTransport) private var engine
    private let instruments = ["Acid Bass 1", "Acid Bass 2", "Drum 1", "Drum 2"]
    var body: some Commands {
        CommandMenu("Presets") {
            if let engine { BuiltinModMenu(engine: engine) }
            else { Menu("Mod-Klangsets") {}.disabled(true) }
            Menu("Mitgelieferte Songs") {
                ForEach(FactorySongPreset.allCases) { preset in
                    Button(preset.title) { engine?.openFactorySong(preset) }
                }
            }.disabled(engine == nil)
            Divider()
            Button("Drumkit-Editor …") { engine?.showsDrumKitEditor = true }
                .disabled(engine == nil || engine?.audioUnitHost != nil || engine?.soundEngineBackend != .cxxDirect)
            Menu("Instrument-Klang sichern …") {
                ForEach(0..<4) { i in Button(instruments[i]) { engine?.saveSoundPreset(unit: i) } }
            }.disabled(engine == nil)
            Menu("Instrument-Klang laden …") {
                ForEach(0..<4) { i in Button(instruments[i]) { engine?.openSoundPreset(unit: i) } }
            }.disabled(engine == nil)
            Divider()
            Button("Rack-Klang sichern …") { engine?.saveSoundPreset(unit: nil) }.disabled(engine == nil)
            Button("Rack-Klang laden …") { engine?.openSoundPreset(unit: nil) }.disabled(engine == nil)
        }
    }
}

@MainActor private struct BuiltinModMenu: View {
    @ObservedObject var engine: AudioEngine
    private static func group(_ name: String) -> String {
        let first = name.uppercased().first ?? "0"
        for (range, title) in [("A"..."D", "A–D"), ("E"..."H", "E–H"), ("I"..."L", "I–L"), ("M"..."P", "M–P"), ("Q"..."T", "Q–T"), ("U"..."Z", "U–Z")] {
            if range.contains(String(first)) { return title }
        }
        return "0–9"
    }
    private func label(_ preset: BuiltinModPreset?, unit: Int?) -> String {
        let targets = unit.map { [$0] } ?? [2, 3]
        let selected = targets.allSatisfy { engine.builtinModID(unit: $0) == preset?.id }
        return (selected ? "✓ " : "") + (preset?.name ?? "Werkssamples")
    }
    var body: some View {
        Menu(engine.isLoadingBuiltinMod ? "Klangset wird vorbereitet …" : "Mod-Klangsets") {
            ForEach(["Beide Drummaschinen", "Drum 1", "Drum 2"], id: \.self) { target in
                let unit: Int? = target == "Drum 1" ? 2 : target == "Drum 2" ? 3 : nil
                Menu(target) {
                    Button(label(nil, unit: unit)) { engine.openBuiltinMod(nil, unit: unit) }
                    Divider()
                    ForEach(["0–9", "A–D", "E–H", "I–L", "M–P", "Q–T", "U–Z"], id: \.self) { group in
                        Menu(group) {
                            ForEach(BuiltinModCatalog.presets.filter { Self.group($0.name) == group }) { preset in
                                Button(label(preset, unit: unit)) { engine.openBuiltinMod(preset, unit: unit) }
                            }
                        }
                    }
                }
            }
        }.disabled(engine.isLoadingBuiltinMod)
    }
}

@MainActor extension AudioEngine {
    private func showPresetError(_ error: Error) {
        let alert = NSAlert(); alert.messageText = "Preset konnte nicht verarbeitet werden"
        alert.informativeText = error.localizedDescription; alert.runModal()
    }
    func openBuiltinMod(_ preset: BuiltinModPreset?, unit: Int?) {
        Task {
            do { try await loadBuiltinMod(preset, unit: unit) }
            catch { showPresetError(error) }
        }
    }
    func openFactorySong(_ preset: FactorySongPreset) {
        do {
            try loadFactorySong(preset)
            RecentFilesStore.shared.addRecent(url: nil, name: preset.title, kind: .factorySong)
            autoSaveCurrentSession()
        }
        catch { showPresetError(error) }
    }
    func saveSoundPreset(unit: Int?) {
        let panel = NSSavePanel(); panel.allowedContentTypes = [UTType(filenameExtension: "redbirdpreset") ?? .data]
        panel.nameFieldStringValue = unit.map { "Instrument-\($0 + 1).redbirdpreset" } ?? "Rack.redbirdpreset"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let name = url.deletingPathExtension().lastPathComponent
            let document: PresetDocument
            if let unit { document = .instrument(try instrumentPreset(unit: unit, name: name)) }
            else { document = .rack(try rackPreset(name: name)) }
            try PresetCodec.write(document, to: url)
        } catch { showPresetError(error) }
    }
    func openSoundPreset(unit: Int?) {
        let panel = NSOpenPanel(); panel.allowedContentTypes = ["redbirdpreset", "rb338preset", "redbirdkit", "rb338kit"].map { UTType(filenameExtension: $0) ?? .data }
        panel.allowsMultipleSelection = false; panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let document = try PresetCodec.read(from: url)
            guard (unit == nil && document.kind == .rack) || (unit != nil && document.kind == .instrument) else { throw RackDocumentError.invalid("Bitte einen passenden Instrument- oder Rack-Klang laden.") }
            try restorePreset(document, unit: unit)
        } catch { showPresetError(error) }
    }
}
