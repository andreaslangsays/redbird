import Foundation

public struct BuiltinModSelection: Codable, Equatable {
    public let formatVersion: Int
    public let catalogPresetIDs: [String]
    public let keptPresetIDs: [String]
    public let excludedPresetIDs: [String]

    public init(presets: [BuiltinModPreset], keptIDs: Set<String>) {
        formatVersion = 1
        catalogPresetIDs = presets.map(\.id).sorted()
        keptPresetIDs = catalogPresetIDs.filter { keptIDs.contains($0) }
        excludedPresetIDs = catalogPresetIDs.filter { !keptIDs.contains($0) }
    }

    public func validate(availableIDs: Set<String>) throws {
        let catalog = Set(catalogPresetIDs), kept = Set(keptPresetIDs), excluded = Set(excludedPresetIDs)
        guard formatVersion == 1, catalog == availableIDs, catalog.count == catalogPresetIDs.count,
              kept.count == keptPresetIDs.count, excluded.count == excludedPresetIDs.count,
              kept.isDisjoint(with: excluded), kept.union(excluded) == catalog else {
            throw RackDocumentError.invalid("Die Set-Auswahl ist ungültig oder gehört zu einer anderen Klangbibliothek.")
        }
    }
}

public struct BuiltinSampleBudget {
    public let totalBytes: Int
    public let keptBytes: Int
    public var savedBytes: Int { totalBytes - keptBytes }

    public init(presets: [BuiltinModPreset], keptIDs: Set<String>, storedBytes: [String: Int]) {
        let all = Set(presets.flatMap { $0.samples.values })
        let kept = Set(presets.filter { keptIDs.contains($0.id) }.flatMap { $0.samples.values })
        totalBytes = all.reduce(0) { $0 + (storedBytes[$1] ?? 0) }
        keptBytes = kept.reduce(0) { $0 + (storedBytes[$1] ?? 0) }
    }
}

public struct BuiltinSampleSize: Codable {
    public let originalBytes: Int
    public let storedBytes: Int
}
