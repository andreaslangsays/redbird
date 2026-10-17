import SwiftUI
import AppKit
import UniformTypeIdentifiers
import RedbirdCore

@MainActor struct KitReviewPanel: View {
    @ObservedObject var engine: AudioEngine
    @StateObject private var selection = KitReviewStore()
    @State private var search = ""
    @State private var filter = "Alle"
    @State private var target = -1
    @State private var status = ""
    @State private var errorMessage = ""
    @State private var showsError = false

    private var visible: [BuiltinModPreset] {
        selection.presets.filter {
            (search.isEmpty || $0.name.localizedStandardContains(search)) &&
            (filter == "Alle" || (filter == "Behalten") == selection.isKept($0.id))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("KLANGSET-TESTVERSION").font(.headline).foregroundStyle(RackDesign.orange)
            Text("Alle Sets bleiben hier hörbar. „Entfernen“ ist nur eine reversible Vormerkung für den nächsten App-Build.")
                .font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 20) {
                Text("\(selection.keptIDs.count) behalten · \(selection.excludedIDs.count) entfernen").bold()
                if selection.sizesLoaded {
                    Text("Set-Daten: \(bytes(selection.budget.keptBytes)) · Ersparnis: \(bytes(selection.budget.savedBytes))")
                } else { ProgressView().controlSize(.small); Text("Größen werden ermittelt …") }
            }.font(.system(size: 12))
            Text("Gemeinsam genutzte Samples zählen nur einmal. Original-Drums und Programmgröße kommen hinzu.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                TextField("Sets suchen …", text: $search).textFieldStyle(.roundedBorder).accessibilityLabel("Testsets suchen")
                Picker("Auswahl", selection: $filter) {
                    Text("Alle").tag("Alle"); Text("Behalten").tag("Behalten"); Text("Entfernen").tag("Entfernen")
                }.pickerStyle(.segmented).frame(width: 250)
                Picker("Ladeziel", selection: $target) {
                    Text("808 + 909").tag(-1); Text("Drum 1").tag(2); Text("Drum 2").tag(3)
                }.frame(width: 165)
            }
            HStack {
                Image(systemName: "lock.fill")
                Text("Original Drum 1 / Drum 2 – immer enthalten").font(.caption.bold())
                Button("Original laden") { engine.openBuiltinMod(nil, unit: target < 0 ? nil : target) }
                    .disabled(engine.isLoadingBuiltinMod)
                Spacer()
                Button("Wiedergabe") { engine.startPlayback() }
                Button("Stopp") { engine.stopPlayback() }
            }
            HStack(spacing: 5) {
                Text("Einzelklänge:").font(.caption)
                ForEach([2, 3], id: \.self) { unit in
                    Text(unit == 2 ? "808" : "909").font(.caption.bold())
                    ForEach(Array(["BD", "SD", "CH", "OH"].enumerated()), id: \.offset) { index, name in
                        Button(name) { engine.controller.liveNoteOn(unit: unit, note: [1, 2, unit == 2 ? 11 : 8, unit == 2 ? 10 : 9][index], velocity: 0.85) }
                            .accessibilityLabel("\(unit == 2 ? "808" : "909") \(name) vorhören")
                    }
                }
            }.disabled(engine.isLoadingBuiltinMod)
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(visible) { preset in row(preset) }
                    if visible.isEmpty { Text("Keine passenden Sets").foregroundStyle(.secondary).padding() }
                }
            }.frame(maxHeight: .infinity)
            HStack {
                Button("Auswahl exportieren …", action: exportSelection).accessibilityLabel("Set-Auswahl exportieren")
                Button("Auswahl importieren …", action: importSelection)
                Menu("Alle …") {
                    Button("Alle behalten") { for preset in selection.presets { selection.setKept(preset.id, true) } }
                    Button("Alle zum Entfernen vormerken") { for preset in selection.presets { selection.setKept(preset.id, false) } }
                }
                Spacer()
                Text(status).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Text("Set laden stoppt die Wiedergabe. Danach „Wiedergabe“ starten oder Einzelklänge vorhören. Patterns bleiben erhalten.")
                .font(.caption).foregroundStyle(.secondary)
        }.task { await selection.loadSizes() }
            .alert("Auswahl konnte nicht verarbeitet werden", isPresented: $showsError) { Button("OK", role: .cancel) {} } message: { Text(errorMessage) }
    }

    private func row(_ preset: BuiltinModPreset) -> some View {
        let kept = selection.isKept(preset.id)
        let loaded = (target < 0 ? [2, 3] : [target]).allSatisfy { engine.builtinModID(unit: $0) == preset.id }
        let size = Set(preset.samples.values).reduce(0) { $0 + (selection.storedBytes[$1] ?? 0) }
        return HStack(spacing: 12) {
            Toggle("Behalten", isOn: Binding(get: { selection.isKept(preset.id) }, set: { selection.setKept(preset.id, $0) }))
                .toggleStyle(.checkbox).frame(width: 95).accessibilityLabel("\(preset.name) behalten")
            Text(preset.name).font(.system(size: 13, weight: .medium)).frame(maxWidth: .infinity, alignment: .leading)
            Text(kept ? "Behalten" : "Entfernen vorgemerkt").font(.caption).foregroundStyle(kept ? Color.green : RackDesign.orange).frame(width: 150, alignment: .leading)
            Text(selection.sizesLoaded ? bytes(size) : "…").font(.caption.monospacedDigit()).frame(width: 85, alignment: .trailing)
                .help("Daten dieses Sets, teilweise mit anderen Sets geteilt. Nicht gleich der Ersparnis beim Entfernen.")
            Button(loaded ? "Geladen" : "Laden") { engine.openBuiltinMod(preset, unit: target < 0 ? nil : target) }
                .frame(width: 85).disabled(engine.isLoadingBuiltinMod).accessibilityLabel("Testset \(preset.name) laden")
        }.padding(8).background(loaded ? RackDesign.orange.opacity(0.12) : Color.white.opacity(0.04)).clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private func bytes(_ count: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(count), countStyle: .file) }

    private func exportSelection() {
        let panel = NSSavePanel(); panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Redbird-Set-Auswahl.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try selection.exportData().write(to: url, options: .atomic); status = "Exportiert: \(url.lastPathComponent)" }
        catch { errorMessage = error.localizedDescription; showsError = true }
    }

    private func importSelection() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.json]; panel.allowsMultipleSelection = false; panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try selection.importData(Data(contentsOf: url)); status = "Auswahl importiert" }
        catch { errorMessage = error.localizedDescription; showsError = true }
    }
}
