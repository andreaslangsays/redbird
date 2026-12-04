import Foundation

public enum RackDocumentError: LocalizedError {
    case invalid(String)
    public var errorDescription: String? { if case let .invalid(reason) = self { return reason }; return nil }
}
public struct StoredParameter: Codable, Equatable {
    public var address: UInt32
    public var value: Float
    public init(address: UInt32, value: Float) { self.address = address; self.value = value }
}
public struct RackSongDocument: Codable, Equatable {
    public var format = "Redbird.song"
    public var version = 1
    public var title: String
    public var patterns303One: [TB303Pattern]
    public var patterns303Two: [TB303Pattern]
    public var patterns808: [TR808Pattern]
    public var patterns909: [TR909Pattern]
    public var selections: [Int]
    public var parameters: [StoredParameter]
    /// Absent in older documents: original sample library for both drum units.
    public var drumKitIDs: [String?]?
    public var mixerConfiguration: MixerConfiguration?
    public var pcfConfiguration: PCFConfiguration?
    public var synthPatches: [SynthPatch]?
    /// Optional Drum 2 LinnDrum / LM-1 / Linn 9000 configuration; absent means original TR-909.
    public var linnDrumPatch: LinnDrumPatch?
    /// Song-only timeline; absent from older documents and rack presets.
    public var arrangement: SongArrangement?
    /// Song-only control automation; absent from documents before version 7.
    public var automation: SongAutomationDocument?
    public init(title: String, patterns303One: [TB303Pattern], patterns303Two: [TB303Pattern], patterns808: [TR808Pattern], patterns909: [TR909Pattern], selections: [Int], parameters: [StoredParameter]) {
        self.title = title; self.patterns303One = patterns303One; self.patterns303Two = patterns303Two
        self.patterns808 = patterns808; self.patterns909 = patterns909; self.selections = selections; self.parameters = parameters
        self.version = (patterns303One + patterns303Two).contains { $0.requiresExtendedFormat } || (patterns808.map(\.stepCount) + patterns909.map(\.stepCount)).contains(where: { $0 > 16 }) ? 3 : ((patterns303One + patterns303Two).contains { $0.freeNotes != nil } ? 2 : 1)
    }
    public func validate() throws {
        guard ["Redbird.song", "Redbird338.song"].contains(format), (1...7).contains(version) else { throw RackDocumentError.invalid("Unbekanntes Songformat oder Version.") }
        guard patterns303One.count == 32, patterns303Two.count == 32, patterns808.count == 32, patterns909.count == 32,
              selections.count == 4, selections.allSatisfy({ (0..<32).contains($0) }) else { throw RackDocumentError.invalid("Ungültige Patternbank oder Auswahl.") }
        if let arrangement { guard version >= 6, arrangement.isValid else { throw RackDocumentError.invalid("Ungültiges Song-Arrangement oder Dokumentversion.") } }
        if let automation {
            guard version >= 7 else { throw RackDocumentError.invalid("Automation benötigt Dokumentversion 7.") }
            try automation.validate()
        }
        if let mixerConfiguration { guard version>=5,mixerConfiguration.isValid else { throw RackDocumentError.invalid("Ungültige Kanal-Mischung oder Dokumentversion.") } }
        if let pcfConfiguration {
            guard version >= 4, pcfConfiguration.isValid else { throw RackDocumentError.invalid("Ungültige Custom-PCF oder Dokumentversion.") }
        }
        if let patches = synthPatches { guard patches.count == 2 else { throw RackDocumentError.invalid("Ungültige Synth-Auswahl.") }; for patch in patches { try patch.validate() } }
        if let linnDrumPatch { try linnDrumPatch.validate() }
        if let kits = drumKitIDs {
            guard kits.count == 2, kits.compactMap({ $0 }).allSatisfy({ BuiltinModCatalog.preset(id: $0) != nil || UserDrumKits.uuid(for: $0) != nil }) else { throw RackDocumentError.invalid("Unbekanntes internes Klangset.") }
        }
        for p in patterns303One + patterns303Two {
            guard version >= 3 || !p.requiresExtendedFormat else { throw RackDocumentError.invalid("Erweiterte Patterns benötigen Dokumentversion 3.") }
            guard version >= 2 || p.freeNotes == nil else { throw RackDocumentError.invalid("Freie Noten benötigen Dokumentversion 2.") }
            try validateBass(p)
        }
        for p in patterns808 { guard version >= 3 || p.stepCount <= 16 else { throw RackDocumentError.invalid("Erweiterte Patterns benötigen Dokumentversion 3.") }; try validate808(p) }
        for p in patterns909 { guard version >= 3 || p.stepCount <= 16 else { throw RackDocumentError.invalid("Erweiterte Patterns benötigen Dokumentversion 3.") }; try validate909(p) }
        let ids = ParameterID.allCases.filter { $0.nativeParameter != nil }
        let expected = Set(ids.map { UInt32($0.nativeParameter!.rawValue) })
        guard parameters.count == expected.count, Set(parameters.map(\.address)) == expected else { throw RackDocumentError.invalid("Unvollständige oder doppelte Parameterliste.") }
        let discrete: Set<ParameterID> = [.s1Waveform, .s1IsMixOn, .s1DistOn, .s1PcfOn, .s1CompOn, .s2Waveform, .s2IsMixOn, .s2DistOn, .s2PcfOn, .s2CompOn, .d8LtIsConga, .d8MtIsConga, .d8HtIsConga, .d8RsIsClaves, .d8CpIsMaracas, .d8IsMixOn, .d8DistOn, .d8PcfOn, .d8CompOn, .d9IsMixOn, .d9DistOn, .d9PcfOn, .d9CompOn, .fxMasterCompOn, .fxPcfOn, .fxPcfIsBP, .fxDelayOn, .fxDelayIsTriplet, .fxDistOn, .fxCompOn]
        for p in parameters {
            guard let id = ids.first(where: { UInt32($0.nativeParameter!.rawValue) == p.address }), id.validated(p.value) == p.value,
                  !discrete.contains(id) || p.value == 0 || p.value == 1 else { throw RackDocumentError.invalid("Parameter außerhalb des gültigen Bereichs.") }
        }
        let values = Dictionary(uniqueKeysWithValues: parameters.map { ($0.address, $0.value) })
        for group: [ParameterID] in [[.s1CompOn, .s2CompOn, .d8CompOn, .d9CompOn, .fxMasterCompOn]] {
            guard mixerConfiguration != nil || group.filter({ values[UInt32($0.nativeParameter!.rawValue)] == 1 }).count <= 1 else { throw RackDocumentError.invalid("Mehrere Ziele für einen exklusiven Effekt.") }
        }
    }
}
public struct RackPatternDocument: Codable, Equatable {
    public var format = "Redbird.pattern"
    public var version = 1
    public var bass: TB303Pattern?
    public var drum808: TR808Pattern?
    public var drum909: TR909Pattern?
    public init(bass: TB303Pattern? = nil, drum808: TR808Pattern? = nil, drum909: TR909Pattern? = nil) { self.bass = bass; self.drum808 = drum808; self.drum909 = drum909; self.version = bass?.requiresExtendedFormat == true || (drum808?.stepCount ?? 16) > 16 || (drum909?.stepCount ?? 16) > 16 ? 3 : (bass?.freeNotes != nil ? 2 : 1) }
    public func validate() throws {
        guard ["Redbird.pattern", "Redbird338.pattern"].contains(format), (1...3).contains(version), [bass != nil, drum808 != nil, drum909 != nil].filter({ $0 }).count == 1 else { throw RackDocumentError.invalid("Ungültiges Patternformat.") }
        if let p = bass {
            guard version >= 3 || !p.requiresExtendedFormat else { throw RackDocumentError.invalid("Erweiterte Patterns benötigen Dokumentversion 3.") }
            guard version >= 2 || p.freeNotes == nil else { throw RackDocumentError.invalid("Freie Noten benötigen Dokumentversion 2.") }
            try validateBass(p)
        }; if let p = drum808 { guard version >= 3 || p.stepCount <= 16 else { throw RackDocumentError.invalid("Erweiterte Patterns benötigen Dokumentversion 3.") }; try validate808(p) }; if let p = drum909 { guard version >= 3 || p.stepCount <= 16 else { throw RackDocumentError.invalid("Erweiterte Patterns benötigen Dokumentversion 3.") }; try validate909(p) }
    }
}
private func validateBass(_ p: TB303Pattern) throws {
    try FreeSynthPatternEditing.validate(p)
}
private func validate808(_ p: TR808Pattern) throws {
    guard (1...64).contains(p.stepCount), p.steps.count == 12, p.steps.allSatisfy({ $0.count == 64 }) else { throw RackDocumentError.invalid("Ungültiges 808-Pattern.") }
}
private func validate909(_ p: TR909Pattern) throws {
    guard (1...64).contains(p.stepCount), p.steps.count == 12,
          p.steps.allSatisfy({ $0.count == 64 && $0.allSatisfy({ $0 <= 4 }) }),
          p.steps[0].allSatisfy({ $0 <= 3 }) else { throw RackDocumentError.invalid("Ungültiges 909-Pattern.") }
}
private extension TB303Pattern {
    var requiresExtendedFormat: Bool {
        stepCount > 16 || mode != .pattern || freeLengthBeats != nil || retainedDurationBeats != nil
    }
}
public enum RackDocumentCodec {
    /// Bounded input large enough for long takes in many independently stored slots.
    public static let maximumDocumentBytes = 536_870_912
    public static func encode<T: Encodable>(_ document: T) throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(document)
    }
    public static func decodeSong(_ data: Data) throws -> RackSongDocument {
        guard data.count <= maximumDocumentBytes else { throw RackDocumentError.invalid("Song-Datei ist zu groß.") }
        if let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           raw["format"] == nil, raw["tracks"] is [Any], raw["song"] is [Any] {
            return try WebSessionBridge.decodeWebSession(data)
        }
        let value = try JSONDecoder().decode(RackSongDocument.self, from: data); try value.validate(); return value
    }
    public static func decodePattern(_ data: Data) throws -> RackPatternDocument {
        guard data.count <= maximumDocumentBytes else { throw RackDocumentError.invalid("Pattern-Datei ist zu groß.") }
        let value = try JSONDecoder().decode(RackPatternDocument.self, from: data); try value.validate(); return value
    }
    public static func write<T: Encodable>(_ document: T, to url: URL) throws { try encode(document).write(to: url, options: .atomic) }
}
