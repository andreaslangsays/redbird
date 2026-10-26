import Foundation
import Combine
import RedbirdCore

@MainActor public final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()
    static let storageKey = "Redbird.Settings.v1"
    private let defaults: UserDefaults
    @Published var profile: SettingsProfile {
        didSet {
            guard profile.isValid else { profile = oldValue; return }
            if let data = try? JSONEncoder().encode(profile) { defaults.set(data, forKey: Self.storageKey) }
        }
    }
    @discardableResult func selectMIDITarget(_ unit: Int, allowComputerKeyboard: Bool = false) -> Bool {
        guard (profile.midi.enabled || allowComputerKeyboard), (0..<4).contains(unit) else { return false }
        if profile.midi.noteTarget != unit { profile.midi.noteTarget = unit }
        return true
    }
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.storageKey),
           let value = try? JSONDecoder().decode(SettingsProfile.self, from: data), value.isValid {
            profile = value
        } else { profile = .init() }
    }
}
