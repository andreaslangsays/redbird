import Foundation

public enum FactorySongContents {
    case legacy(RBSSong)
    case native(RackSongDocument)

    public var synth1Patterns: [TB303Pattern] {
        switch self { case .legacy(let song): return song.synth1Patterns; case .native(let song): return song.patterns303One }
    }
    public var synth2Patterns: [TB303Pattern] {
        switch self { case .legacy(let song): return song.synth2Patterns; case .native(let song): return song.patterns303Two }
    }
}

/// Factory compositions and legacy templates, independent of the source checkout.
public enum FactorySongPreset: String, CaseIterable, Identifiable, Sendable {
    case redbirdDefault
    case silentDefault
    case neonAcid, voltageSteps, afterhoursKeys, echoHarbour, glassSkyline

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .redbirdDefault: return "Redbird 1.0 Default Song"
        case .silentDefault: return "Silent Default Song"
        case .neonAcid: return "Neon Acid"
        case .voltageSteps: return "Voltage Steps"
        case .afterhoursKeys: return "Afterhours Keys"
        case .echoHarbour: return "Echo Harbour"
        case .glassSkyline: return "Glass Skyline"
        }
    }

    public func load() throws -> FactorySongContents {
        if let document = FactorySongCompositions.make(self) {
            try document.validate()
            return .native(document)
        }
        guard let url = Bundle.module.url(forResource: title, withExtension: "rbs", subdirectory: "FactorySongs") else {
            throw RackDocumentError.invalid("Mitgelieferter Song fehlt: \(title)")
        }
        let data = try Data(contentsOf: url)
        guard var song = RBSParser.parse(data: data, filename: url.lastPathComponent) else {
            throw RackDocumentError.invalid("Mitgelieferter Song ist ungültig: \(title)")
        }
        song.title = title
        return .legacy(song)
    }
}

public enum DefaultSongs {
    public static func loadDefaultSong() -> RBSSong? {
        guard let contents = try? FactorySongPreset.redbirdDefault.load(), case let .legacy(song) = contents else { return nil }
        return song
    }
}
