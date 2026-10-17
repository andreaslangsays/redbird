import Foundation

/// Retain the old settings key and copy missing preferences once on app upgrade.
enum AppPreferenceMigration {
    static func copyMissing(from legacy: [String: Any], to defaults: UserDefaults) {
        for (key, value) in legacy where defaults.object(forKey: key) == nil { defaults.set(value, forKey: key) }
    }
    static func migrateLegacyDomain(
        bundleIdentifier: String? = Bundle.main.bundleIdentifier,
        defaults: UserDefaults = .standard,
        readDomain: (String) -> [String: Any]? = { UserDefaults.standard.persistentDomain(forName: $0) }
    ) {
        let legacyDomain: String
        switch bundleIdentifier {
        case "local.redbird.app": legacyDomain = "local.redbird338.app"
        case "local.redbird.kitreview": legacyDomain = "local.redbird338.kitreview"
        default: return
        }
        let marker = "Redbird.LegacyPreferencesMigrated.v1"
        guard !defaults.bool(forKey: marker) else { return }
        copyMissing(from: readDomain(legacyDomain) ?? [:], to: defaults)
        defaults.set(true, forKey: marker)
    }
}
