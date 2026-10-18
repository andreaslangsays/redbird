import Foundation
import Combine
import RedbirdCore

public struct RecentItem: Codable, Identifiable, Equatable {
    public enum Kind: String, Codable {
        case song        // .redbirdsong, .rb338song
        case rbs         // .rbs (vintage ReBirth song)
        case pattern     // .redbirdpattern, .rb338pattern
        case factorySong // FactorySongPreset
    }
    
    public var id: String { url?.path ?? name }
    public let url: URL?
    public let name: String
    public let kind: Kind
    public let unit: Int? // For patterns: 0 (Synth 1), 1 (Synth 2), 2 (Drum 1), 3 (Drum 2)
    public let lastOpened: Date
    
    public var tag: String {
        switch kind {
        case .song: return "[Song]"
        case .rbs: return "[RBS]"
        case .pattern:
            let unitName: String
            switch unit {
            case 0: unitName = "S1"
            case 1: unitName = "S2"
            case 2: unitName = "D1"
            case 3: unitName = "D2"
            default: unitName = "Pat"
            }
            return "[\(unitName)]"
        case .factorySong: return "[Werk]"
        }
    }
    
    public var displayTitle: String {
        "\(tag) \(name)"
    }
}

@MainActor public final class RecentFilesStore: ObservableObject {
    public static let shared = RecentFilesStore()
    public static let maxCount = 20
    private static let recentsKey = "Redbird.RecentFiles.v1"
    private static let lastProjectKey = "Redbird.LastProjectURL.v1"
    private static let lastProjectNameKey = "Redbird.LastProjectName.v1"
    private static let lastProjectKindKey = "Redbird.LastProjectKind.v1"
    
    private let defaults: UserDefaults
    @Published public private(set) var items: [RecentItem] = []
    
    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        loadRecents()
    }
    
    public var lastProjectURL: URL? {
        get {
            guard let str = defaults.string(forKey: Self.lastProjectKey) else { return nil }
            return URL(fileURLWithPath: str)
        }
        set {
            if let newValue {
                defaults.set(newValue.path, forKey: Self.lastProjectKey)
            } else {
                defaults.removeObject(forKey: Self.lastProjectKey)
            }
        }
    }
    
    public var lastProjectName: String? {
        get { defaults.string(forKey: Self.lastProjectNameKey) }
        set {
            if let newValue {
                defaults.set(newValue, forKey: Self.lastProjectNameKey)
            } else {
                defaults.removeObject(forKey: Self.lastProjectNameKey)
            }
        }
    }
    
    public var lastProjectKind: RecentItem.Kind? {
        get {
            guard let raw = defaults.string(forKey: Self.lastProjectKindKey) else { return nil }
            return RecentItem.Kind(rawValue: raw)
        }
        set {
            if let newValue {
                defaults.set(newValue.rawValue, forKey: Self.lastProjectKindKey)
            } else {
                defaults.removeObject(forKey: Self.lastProjectKindKey)
            }
        }
    }
    
    public var autoSaveSessionURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("Redbird", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("AutoSave_LastSession.redbirdsong")
    }
    
    private func loadRecents() {
        guard let data = defaults.data(forKey: Self.recentsKey) else { return }
        do {
            let decoded = try JSONDecoder().decode([RecentItem].self, from: data)
            items = decoded
        } catch {
            items = []
        }
    }
    
    private func saveRecents() {
        do {
            let data = try JSONEncoder().encode(items)
            defaults.set(data, forKey: Self.recentsKey)
        } catch {
            // ignore
        }
    }
    
    public func addRecent(url: URL?, name: String, kind: RecentItem.Kind, unit: Int? = nil) {
        let targetID = url?.path ?? name
        // Remove existing item if present
        items.removeAll { ($0.url?.path ?? $0.name) == targetID }
        
        let newItem = RecentItem(
            url: url,
            name: name,
            kind: kind,
            unit: unit,
            lastOpened: Date()
        )
        items.insert(newItem, at: 0)
        if items.count > Self.maxCount {
            items = Array(items.prefix(Self.maxCount))
        }
        saveRecents()
        
        if kind == .song || kind == .rbs {
            if let url {
                lastProjectURL = url
                lastProjectName = name
                lastProjectKind = kind
            }
        } else if kind == .factorySong {
            lastProjectURL = nil
            lastProjectName = name
            lastProjectKind = .factorySong
        }
    }
    
    public func removeRecent(id: String) {
        items.removeAll { $0.id == id }
        saveRecents()
    }
    
    public func clearRecents() {
        items.removeAll()
        defaults.removeObject(forKey: Self.recentsKey)
        lastProjectURL = nil
        lastProjectName = nil
        lastProjectKind = nil
    }
}
