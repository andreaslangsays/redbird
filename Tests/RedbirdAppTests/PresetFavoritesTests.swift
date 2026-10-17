import XCTest
@testable import Redbird

@MainActor final class PresetFavoritesTests: XCTestCase {
    func testFavoritesSurviveBrowserRecreationAndCanBeRemoved() {
        let suite = "Redbird.FavoritesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = PresetFavoritesStore(defaults: defaults)
        XCTAssertTrue(store.ids.isEmpty)
        store.toggle("mod.trancer")
        store.toggle(PresetFavoritesStore.originalID)
        let reopened = PresetFavoritesStore(defaults: defaults)
        XCTAssertEqual(reopened.ids, ["mod.trancer", PresetFavoritesStore.originalID])
        reopened.toggle("mod.trancer")
        XCTAssertEqual(PresetFavoritesStore(defaults: defaults).ids, [PresetFavoritesStore.originalID])
    }
}
