import AppKit
import AVFoundation
import RedbirdCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor struct DrumKitEditor: View {
    let engine: AudioEngine
    @Environment(\.dismiss) private var dismiss
    @State private var family: InstrumentFamily = .tr808
    @State private var slot = 1000
    @State private var name = "Eigenes Drumkit"
    @State private var edits: [Int: DrumSampleEdit] = [:]
    @State private var player: AVAudioPlayer?
    @State private var hasLoadedActiveKits = false
    @State private var working = false
    @State private var status = ""
    @State private var failed = false
    private let factory = DrumSampleManager.bundledURLs()
    private static let packageType = UTType(filenameExtension: "redbirdkit", conformingTo: .package) ?? UTType(exportedAs: "local.redbird.drumkit", conformingTo: .package)
    private var current: DrumSampleEdit? {
        edits[slot] ?? factory[slot].map { DrumSampleEdit(source: $0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Drumkit-Editor").font(.title2.bold())
                Spacer()
                Button("Fertig") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            HStack(spacing: 14) {
                Picker("Drummaschine", selection: $family) {
                    Text("Drum 1 · TR-808").tag(InstrumentFamily.tr808)
                    Text("Drum 2 · TR-909").tag(InstrumentFamily.tr909)
                }
                TextField("Kit-Name", text: $name).textFieldStyle(.roundedBorder)
            }
            HStack(alignment: .top, spacing: 16) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 3) {
                            ForEach(family.sampleIDs.filter { $0 != 1024 }, id: \.self) { id in
                                Button { slot = id } label: {
                                    HStack {
                                        Text(Self.label(id))
                                        Spacer()
                                        if edits[id] != nil { Image(systemName: "waveform").accessibilityLabel("Bearbeitet") }
                                    }
                                }.buttonStyle(RackButtonStyle(selected: slot == id, compact: true)).id(id)
                            }
                        }.padding(8)
                    }.onChange(of: family) { _ in proxy.scrollTo(slot, anchor: .top) }
                }.frame(width: 230)
                .background(RackDesign.darkChassisDeep)
                VStack(alignment: .leading, spacing: 13) {
                    Text(Self.label(slot)).font(.headline.monospaced()).foregroundStyle(RackDesign.amber)
                    Text(edits[slot].map { $0.source == factory[slot] ? "Werkssample" : $0.source.lastPathComponent } ?? "Werkssample")
                        .lineLimit(1).help(current?.source.lastPathComponent ?? "")
                    HStack {
                        Button("Sample importieren …", action: chooseSample)
                        Button("Vorhören", action: preview).disabled(current == nil)
                        Button("Werkssample") { edits.removeValue(forKey: slot) }.disabled(edits[slot] == nil)
                    }
                    Divider()
                    control("Pegel", key: \.levelDB, range: -36...12, step: 0.5, unit: "dB")
                    filter("Hochpass", key: \.highPassHz, range: 20...4_000, initial: 120)
                    filter("Tiefpass", key: \.lowPassHz, range: 100...20_000, initial: 8_000)
                    Text("Filter und Pegel werden in das Sample eingerechnet. Stereo-Importe werden zu Mono gemischt.")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
                .background(RackDesign.graphite)
            }.frame(height: 304)
            HStack {
                Button("Kit laden …", action: openKit)
                Button("Neues Kit") {
                    for id in family.sampleIDs { edits.removeValue(forKey: id) }
                    name = "Eigenes Drumkit"
                    status = ""
                }
                Spacer()
                if working { ProgressView().controlSize(.small) }
                Text(status).foregroundStyle(failed ? Color.red : .secondary).lineLimit(2)
                Button("Sichern & aktivieren …", action: saveKit)
                    .buttonStyle(RackButtonStyle(selected: true))
                    .disabled(engine.isLoadingBuiltinMod || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(25).frame(width: 810)
        .modifier(RackPanelSurface()).buttonStyle(RackButtonStyle()).tint(RackDesign.orange)
        .preferredColorScheme(.dark).disabled(working).interactiveDismissDisabled(working)
        .onAppear {
            guard !hasLoadedActiveKits else { return }
            hasLoadedActiveKits = true
            for (id, url) in engine.presetSampleURLs where factory[id] != url {
                edits[id] = DrumSampleEdit(source: url)
            }
        }
        .onChange(of: family) { family in slot = family.sampleIDs.first ?? 1000; player?.stop() }
        .onDisappear { player?.stop() }
    }

    private func editValue(_ key: WritableKeyPath<DrumSampleEdit, Double>) -> Binding<Double> {
        Binding(get: { current?[keyPath: key] ?? 0 }, set: { value in
            guard var edit = current else { return }
            edit[keyPath: key] = value
            edits[slot] = edit
        })
    }

    private func control(_ label: String, key: WritableKeyPath<DrumSampleEdit, Double>,
                         range: ClosedRange<Double>, step: Double, unit: String) -> some View {
        let value = editValue(key)
        return HStack {
            Text(label).frame(width: 95, alignment: .leading)
            Slider(value: value, in: range, step: step).accessibilityLabel(label)
            Text("\(value.wrappedValue.formatted()) \(unit)")
                .monospacedDigit().frame(width: 78, alignment: .trailing)
        }
    }

    private func filter(_ label: String, key: WritableKeyPath<DrumSampleEdit, Double>,
                        range: ClosedRange<Double>, initial: Double) -> some View {
        let value = editValue(key)
        let enabled = Binding(get: { value.wrappedValue > 0 }, set: { value.wrappedValue = $0 ? initial : 0 })
        let frequency = Binding(
            get: { log(max(range.lowerBound, value.wrappedValue)) },
            set: { value.wrappedValue = exp($0).rounded() }
        )
        return HStack {
            Toggle(label, isOn: enabled).toggleStyle(.checkbox).frame(width: 95, alignment: .leading)
            Slider(value: frequency, in: log(range.lowerBound)...log(range.upperBound))
                .disabled(!enabled.wrappedValue)
                .accessibilityLabel("\(label) Frequenz")
                .accessibilityValue(enabled.wrappedValue ? "\(value.wrappedValue.formatted()) Hz" : "Aus")
            Text(enabled.wrappedValue ? "\(value.wrappedValue.formatted()) Hz" : "Aus")
                .monospacedDigit().frame(width: 78, alignment: .trailing)
        }
    }

    private func chooseSample() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        var edit = current ?? DrumSampleEdit(source: url)
        edit.source = url
        edits[slot] = edit
    }

    private func preview() {
        guard let edit = current else { return }
        perform {
            let audio = try await Task.detached(priority: .userInitiated) { try edit.bakedAudio() }.value
            player = try AVAudioPlayer(data: audio, fileTypeHint: AVFileType.caf.rawValue)
            player?.play()
        }
    }

    private func openKit() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.treatsFilePackagesAsDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        perform {
            let kit = try await engine.loadUserDrumKit(from: url)
            engine.autoSaveCurrentSession()
            family = kit.family
            slot = kit.family.sampleIDs.first ?? 1000
            name = kit.metadata.name
            let sources = engine.presetSampleURLs
            for slot in kit.slots {
                edits[slot.sampleID] = slot.assetID.flatMap { _ in sources[slot.sampleID] }.map { DrumSampleEdit(source: $0) }
            }
            status = "Kit geladen"
        }
    }

    private func saveKit() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [Self.packageType]
        panel.nameFieldStringValue = "\(name).redbirdkit"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let replace = FileManager.default.fileExists(atPath: url.path)
        let edits = edits
        var kit = DrumKitManifest.original(family)
        kit.metadata = PresetMetadata(name: name)
        let draft = kit
        perform {
            let library = try UserDrumKits.packageURL(for: draft.metadata.id).deletingLastPathComponent()
            guard library.resolvingSymlinksInPath() != url.deletingLastPathComponent().resolvingSymlinksInPath() else {
                throw RackDocumentError.invalid("Wähle zum Sichern einen Ordner außerhalb der internen Drumkit-Bibliothek.")
            }
            try await Task.detached(priority: .userInitiated) {
                var kit = draft
                var assets: [String: Data] = [:]
                for index in kit.slots.indices {
                    let id = kit.slots[index].sampleID
                    guard let edit = edits[id] else { continue }
                    let bytes = try edit.bakedAudio()
                    let key = String(id)
                    kit.assets.append(.make(id: key, path: "Samples/\(key).caf", data: bytes))
                    kit.slots[index] = .init(sampleID: id, assetID: key)
                    assets[key] = bytes
                }
                try PresetPackage.write(.kit(kit), assets: assets, to: url, replacingExisting: replace)
            }.value
            try await engine.loadUserDrumKit(from: url)
            engine.autoSaveCurrentSession()
            status = "Kit gesichert und aktiv"
        }
    }

    private func perform(_ operation: @escaping @MainActor () async throws -> Void) {
        failed = false
        status = ""
        working = true
        player?.stop()
        Task {
            defer { working = false }
            do { try await operation() }
            catch { failed = true; status = error.localizedDescription }
        }
    }

    private static func label(_ id: Int) -> String {
        let names808 = ["Kick", "Snare 1", "Snare 2", "Snare 3", "Snare 4", "Snare 5",
                        "Snare Noise 1", "Snare Noise 2", "Snare Noise 3", "Snare Noise 4",
                        "Cowbell", "Closed Hi-Hat", "Claves", "Cymbal", "Open Hi-Hat",
                        "Mid Conga", "Low Tom", "Mid Tom", "High Tom", "Maracas", "Low Conga",
                        "Clap", "High Conga", "Rimshot"]
        let names909 = ["Kick 1", "Kick 2", "Kick 3", "Kick 4", "Snare 1", "Snare 2", "Snare 3",
                        "Snare 4", "Snare 5", "Snare Noise 1", "Snare Noise 2", "Snare Noise 3",
                        "Low Tom", "Mid Tom", "High Tom", "Rimshot", "Clap", "Closed Hi-Hat",
                        "Open Hi-Hat", "Crash", "Ride"]
        return "\(id < 1025 ? names808[id - 1000] : names909[id - 1025]) · \(id)"
    }
}
