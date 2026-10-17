import Foundation
import Combine

/// UI-only library preference; starring a sound never alters the audio engine.
@MainActor final class PresetFavoritesStore: ObservableObject {
    static let originalID = "factory.original"
    private static let key = "Redbird.PresetFavorites.v1"
    private let defaults: UserDefaults
    @Published private(set) var ids: Set<String>

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        ids = Set(defaults.stringArray(forKey: Self.key) ?? [])
    }

    func contains(_ id: String) -> Bool { ids.contains(id) }

    func toggle(_ id: String) {
        if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
        defaults.set(ids.sorted(), forKey: Self.key)
    }
}
