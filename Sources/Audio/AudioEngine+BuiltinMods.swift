import Foundation
import RedbirdCore

@MainActor extension AudioEngine {
    func builtinModID(unit: Int) -> String? { (2...3).contains(unit) ? loadedModIDs[unit - 2] : nil }

    func drumKitTitle(unit: Int) -> String {
        if unit == 3 && tr909State.engineKind.isLinn {
            return tr909State.engineKind.shortTitle
        }
        guard let id = builtinModID(unit: unit) else { return "Werkssamples" }
        if UserDrumKits.uuid(for: id) != nil { return "Eigenes Kit" }
        return BuiltinModCatalog.preset(id: id)?.name ?? "Werkssamples"
    }

    /// Decode and verify away from UI/render threads; a failed preparation preserves the rack.
    func loadBuiltinMod(_ preset: BuiltinModPreset?, unit: Int?) async throws {
        guard soundEngineBackend == .cxxDirect, unit == nil || unit == 2 || unit == 3 else {
            throw RackDocumentError.invalid("Klangsets benötigen die C++-Drummaschinen.")
        }
        guard !isLoadingBuiltinMod else { throw RackDocumentError.invalid("Ein Klangset wird bereits vorbereitet.") }
        isLoadingBuiltinMod = true
        defer { isLoadingBuiltinMod = false }
        var ids = loadedModIDs
        for i in 0..<2 where unit == nil || unit == i + 2 { ids[i] = preset?.id }
        let fallback = DrumSampleManager.bundledURLs()
        let current = presetSampleURLs
        let samples = try await Task.detached(priority: .userInitiated) {
            let selected = try preset?.sampleURLs(fallback: fallback) ?? fallback
            var urls = current
            for i in 0..<2 where unit == nil || unit == i + 2 {
                for id in (i == 0 ? InstrumentFamily.tr808 : .tr909).sampleIDs { urls[id] = selected[id] }
            }
            return try prepareSamples(urls: urls)
        }.value
        try replacePreparedSamples(samples, unit: unit)
        loadedModIDs = ids
        audioUnitHost?.updateSongDocument(songDocument(title: documentTitle))
    }

    nonisolated private static func urlsForBuiltinKits(_ ids: [String?], fallback: [Int: URL], current: [Int: URL], unit: Int?) throws -> [Int: URL] {
        guard ids.count == 2 else { throw RackDocumentError.invalid("Ungültige Kit-Auswahl.") }
        var result = current
        for i in 0..<2 where unit == nil || unit == i + 2 {
            let family: InstrumentFamily = i == 0 ? .tr808 : .tr909
            let source: [Int: URL]
            if let id = ids[i], let uuid = UserDrumKits.uuid(for: id) {
                source = try UserDrumKits.sampleURLs(for: uuid, family: family, fallback: fallback)
            } else if let id = ids[i] {
                guard let mod = BuiltinModCatalog.preset(id: id) else { throw RackDocumentError.invalid("Unbekanntes Klangset: \(id)") }
                source = try mod.sampleURLs(fallback: fallback)
            } else { source = fallback }
            for id in family.sampleIDs { result[id] = source[id] }
        }
        return result
    }
    /// Used by synchronous document import; validation/preparation precedes kernel replacement.
    func restoreBuiltinKits(_ ids: [String?], unit: Int? = nil) throws {
        guard !isLoadingBuiltinMod else { throw RackDocumentError.invalid("Ein Klangset wird bereits vorbereitet.") }
        let urls = try Self.urlsForBuiltinKits(ids, fallback: DrumSampleManager.bundledURLs(), current: presetSampleURLs, unit: unit)
        guard ids != loadedModIDs || urls != presetSampleURLs else { return }
        try replaceSamples(urls: urls, unit: unit)
        loadedModIDs = ids
        audioUnitHost?.updateSongDocument(songDocument(title: documentTitle))
    }
}
