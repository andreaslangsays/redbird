import XCTest
import RedbirdCore
@testable import Redbird

@MainActor final class AppPreferenceMigrationTests: XCTestCase {
    func testExistingSettingsAndZoomMigrateWithoutOverwritingNewChoices() throws {
        let suite = "RedbirdMigration.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        // Use the same isolated store for migration and SettingsStore.
        defer { for key in [SettingsStore.storageKey, "rackReferenceZoomMode", "existing"] { defaults.removeObject(forKey: key) }; UserDefaults().removePersistentDomain(forName: suite) }
        var profile = SettingsProfile(); profile.midiChannel = 7; profile.unitTrims[2] = -2
        let data = try JSONEncoder().encode(profile)
        defaults.set("keep", forKey: "existing")
        AppPreferenceMigration.copyMissing(from: [SettingsStore.storageKey: data, "rackReferenceZoomMode": "fit", "existing": "old"], to: defaults)
        XCTAssertEqual(SettingsStore(defaults: defaults).profile, profile)
        XCTAssertEqual(defaults.string(forKey: "rackReferenceZoomMode"), "fit")
        XCTAssertEqual(defaults.string(forKey: "existing"), "keep")
        defaults.set("100", forKey: "rackReferenceZoomMode")
        AppPreferenceMigration.copyMissing(from: ["rackReferenceZoomMode": "fit"], to: defaults)
        XCTAssertEqual(defaults.string(forKey: "rackReferenceZoomMode"), "100")
    }
    func testEachAppVariantMigratesItsOwnDomainOnlyOnce() {
        for (current, legacy) in [("local.redbird.app", "local.redbird338.app"),
                                  ("local.redbird.kitreview", "local.redbird338.kitreview")] {
            let suite = "RedbirdMigration.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            var requested: [String] = []
            AppPreferenceMigration.migrateLegacyDomain(bundleIdentifier: current, defaults: defaults) { domain in
                requested.append(domain)
                return ["Redbird.KitReview.excluded.v1": ["selected-kit"], "favorite": domain]
            }
            XCTAssertEqual(requested, [legacy])
            XCTAssertEqual(defaults.string(forKey: "favorite"), legacy)
            XCTAssertEqual(defaults.stringArray(forKey: "Redbird.KitReview.excluded.v1"), ["selected-kit"])
            AppPreferenceMigration.migrateLegacyDomain(bundleIdentifier: current, defaults: defaults) { _ in
                XCTFail("Migration must run only once")
                return nil
            }
        }
    }

}
