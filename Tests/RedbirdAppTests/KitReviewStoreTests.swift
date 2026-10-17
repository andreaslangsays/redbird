import XCTest
import RedbirdCore
@testable import Redbird

@MainActor final class KitReviewStoreTests: XCTestCase {
    func testSelectionIsReversiblePersistentAndIndependentOfFavorites() throws {
        let suite = "KitReviewTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let presets = BuiltinModCatalog.presets
        let preset = try XCTUnwrap(presets.first)
        let store = KitReviewStore(defaults: defaults, presets: presets)
        XCTAssertTrue(store.isKept(preset.id))
        store.setKept(preset.id, false)
        XCTAssertFalse(store.isKept(preset.id))
        XCTAssertFalse(KitReviewStore(defaults: defaults, presets: presets).isKept(preset.id))
        let exported = try JSONDecoder().decode(BuiltinModSelection.self, from: store.exportData())
        XCTAssertTrue(exported.excludedPresetIDs.contains(preset.id))
        XCTAssertEqual(BuiltinModCatalog.presets.count, presets.count)
        store.setKept(preset.id, true)
        XCTAssertTrue(store.isKept(preset.id))
        try store.importData(JSONEncoder().encode(exported))
        XCTAssertFalse(store.isKept(preset.id))
        XCTAssertThrowsError(try store.importData(Data("{}".utf8)))
        XCTAssertFalse(store.isKept(preset.id))
    }
}
