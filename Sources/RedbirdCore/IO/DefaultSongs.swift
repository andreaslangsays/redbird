import Foundation

/// Original song templates bundled with the app; independent of the source checkout.
public enum FactorySongPreset: String, CaseIterable, Identifiable, Sendable {
    case redbirdDefault
    case silentDefault

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .redbirdDefault: return "Redbird 1.0 Default Song"
        case .silentDefault: return "Silent Default Song"
        }
    }

    public func load() throws -> RBSSong {
        guard let url = Bundle.module.url(forResource: title, withExtension: "rbs", subdirectory: "FactorySongs") else {
            throw RackDocumentError.invalid("Mitgelieferter Song fehlt: \(title)")
        }
        let data = try Data(contentsOf: url)
        guard var song = RBSParser.parse(data: data, filename: url.lastPathComponent) else {
            throw RackDocumentError.invalid("Mitgelieferter Song ist ungültig: \(title)")
        }
        song.title = title
        return song
    }
}

public enum DefaultSongs {
    public static func loadDefaultSong() -> RBSSong? {
        try? FactorySongPreset.redbirdDefault.load()
    }
}
