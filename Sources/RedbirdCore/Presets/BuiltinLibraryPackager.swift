import Foundation

public struct BuiltinPackReport: Codable {
    public let presetCount: Int
    public let sampleCount: Int
    public let originalBytes: Int
    public let storedBytes: Int
}

public enum BuiltinLibraryPackager {
    public static func pack(source: URL, destination: URL, selection: BuiltinModSelection?) throws -> BuiltinPackReport {
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            throw RackDocumentError.invalid("Das Packziel muss neu sein, damit keine alten Samples übrig bleiben.")
        }
        let data = try Data(contentsOf: source.appendingPathComponent("catalog.json"))
        let presets = try JSONDecoder().decode([BuiltinModPreset].self, from: data)
        let ids = Set(presets.map(\.id))
        guard ids.count == presets.count else { throw RackDocumentError.invalid("Doppelte Klangset-IDs.") }
        try selection?.validate(availableIDs: ids)
        let keptIDs = selection.map { Set($0.keptPresetIDs) } ?? ids
        let kept = presets.filter { keptIDs.contains($0.id) }
        let hashes = Set(kept.flatMap { $0.samples.values })
        let samples = destination.appendingPathComponent("Samples", isDirectory: true)
        try FileManager.default.createDirectory(at: samples, withIntermediateDirectories: true)
        var sizes: [String: BuiltinSampleSize] = [:]
        for hash in hashes.sorted() {
            let url = try BuiltinSampleArchive.resolve(hash: hash, directory: source.appendingPathComponent("Samples"))
            let original = try Data(contentsOf: url)
            let packed = try BuiltinSampleArchive.pack(original)
            guard try BuiltinSampleArchive.unpack(packed) == original else {
                throw RackDocumentError.invalid("Kompressionsprüfung fehlgeschlagen: \(hash)")
            }
            let usePacked = packed.count < original.count
            let stored = usePacked ? packed : original
            try stored.write(to: samples.appendingPathComponent(hash + (usePacked ? ".lzfse" : ".aiff")))
            sizes[hash] = BuiltinSampleSize(originalBytes: original.count, storedBytes: stored.count)
        }
        guard let catalog = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw RackDocumentError.invalid("Ungültiger Klangset-Katalog.")
        }
        let filtered = catalog.filter { ($0["id"] as? String).map(keptIDs.contains) ?? false }
        try JSONSerialization.data(withJSONObject: filtered, options: [.prettyPrinted, .sortedKeys])
            .write(to: destination.appendingPathComponent("catalog.json"))
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(sizes).write(to: destination.appendingPathComponent("sample-sizes.json"))
        return BuiltinPackReport(presetCount: kept.count, sampleCount: hashes.count,
                                 originalBytes: sizes.values.reduce(0) { $0 + $1.originalBytes },
                                 storedBytes: sizes.values.reduce(0) { $0 + $1.storedBytes })
    }
}
