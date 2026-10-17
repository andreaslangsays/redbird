import Foundation
import Combine
import RedbirdCore

@MainActor final class KitReviewStore: ObservableObject {
    static var isReviewBuild: Bool { Bundle.main.object(forInfoDictionaryKey: "RB338KitReview") as? Bool == true }
    private static let key = "Redbird.KitReview.excluded.v1"
    let presets: [BuiltinModPreset]
    private let defaults: UserDefaults
    @Published private(set) var excludedIDs: Set<String>
    @Published private(set) var storedBytes: [String: Int] = [:]
    @Published private(set) var sizesLoaded = false

    init(defaults: UserDefaults = .standard, presets: [BuiltinModPreset] = BuiltinModCatalog.presets) {
        self.defaults = defaults; self.presets = presets
        excludedIDs = Set(defaults.stringArray(forKey: Self.key) ?? []).intersection(Set(presets.map(\.id)))
    }

    var keptIDs: Set<String> { Set(presets.map(\.id)).subtracting(excludedIDs) }
    var budget: BuiltinSampleBudget { BuiltinSampleBudget(presets: presets, keptIDs: keptIDs, storedBytes: storedBytes) }
    func isKept(_ id: String) -> Bool { !excludedIDs.contains(id) }

    func setKept(_ id: String, _ kept: Bool) {
        guard presets.contains(where: { $0.id == id }) else { return }
        if kept { excludedIDs.remove(id) } else { excludedIDs.insert(id) }
        defaults.set(excludedIDs.sorted(), forKey: Self.key)
    }

    func exportData() throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(BuiltinModSelection(presets: presets, keptIDs: keptIDs))
    }

    func importData(_ data: Data) throws {
        let selection = try JSONDecoder().decode(BuiltinModSelection.self, from: data)
        try selection.validate(availableIDs: Set(presets.map(\.id)))
        excludedIDs = Set(selection.excludedPresetIDs)
        defaults.set(excludedIDs.sorted(), forKey: Self.key)
    }

    func loadSizes() async {
        storedBytes = await Task.detached(priority: .utility) { BuiltinModCatalog.storedSampleBytes() }.value
        sizesLoaded = true
    }
}
