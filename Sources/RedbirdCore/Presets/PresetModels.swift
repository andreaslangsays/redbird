import Foundation

public enum InstrumentFamily: String, Codable, CaseIterable {
    case tb303, tr808, tr909
    public var soundIDs: [ParameterID] {
        PresetParameterSchema.originalIDs.filter {
            guard let p = $0.nativeParameter else { return false }; let a = UInt32(p.rawValue)
            switch self {
            case .tb303: return (0x1000..<0x1007).contains(a)
            case .tr808: return (0x3000..<0x301b).contains(a)
            case .tr909: return (0x4000..<0x401c).contains(a)
            }
        }
    }
    public var sampleIDs: [Int] {
        switch self { case .tb303: return []; case .tr808: return Array(1000...1024); case .tr909: return Array(1025...1045) }
    }
}
public struct EngineDescriptor: Codable, Equatable {
    public var id: String
    public var version: Int
    public init(id: String, version: Int) { self.id = id; self.version = version }
    public static let cxx303 = EngineDescriptor(id: "redbird.cxx303", version: 1)
    public static let cxxDrums = EngineDescriptor(id: "redbird.cxxdrums", version: 1)
    public static let cxxEffects = EngineDescriptor(id: "redbird.cxxeffects", version: 1)
    public static let factorySamples = EngineDescriptor(id: "redbird.factory.drums", version: 1)
    public var isValid: Bool { !id.isEmpty && id.count <= 128 && version > 0 }
}
public struct PresetMetadata: Codable, Equatable {
    public var id: UUID
    public var name: String
    public var author: String
    public var tags: [String]
    public init(name: String, author: String = "", tags: [String] = []) {
        id = UUID(); self.name = name; self.author = author; self.tags = tags
    }
    public func validate() throws {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, name.count <= 256, author.count <= 256,
              tags.count <= 32, tags.allSatisfy({ !$0.isEmpty && $0.count <= 64 }) else { throw RackDocumentError.invalid("Ungültige Preset-Metadaten.") }
    }
}
public struct InstrumentSoundPreset: Codable, Equatable {
    public var metadata: PresetMetadata
    public var family: InstrumentFamily
    public var engine: EngineDescriptor
    /// Canonical TB-303 addresses always use the first unit (0x1000), independent of load target.
    public var parameters: [StoredParameter]
    public var kit: DrumKitManifest?
    public var synthPatch: SynthPatch?
    public var linnDrumPatch: LinnDrumPatch?
    public init(metadata: PresetMetadata, family: InstrumentFamily, engine: EngineDescriptor, parameters: [StoredParameter], kit: DrumKitManifest? = nil) {
        self.metadata = metadata; self.family = family; self.engine = engine; self.parameters = parameters; self.kit = kit
    }
    public static func defaults(_ family: InstrumentFamily, name: String) -> Self {
        .init(metadata: .init(name: name), family: family, engine: family == .tb303 ? .cxx303 : .cxxDrums,
              parameters: family.soundIDs.map { .init(address: UInt32($0.nativeParameter!.rawValue), value: $0.nativeParameter!.defaultValue) },
              kit: family == .tb303 ? nil : .original(family))
    }
    public func validate() throws {
        try metadata.validate()
        guard engine.isValid else { throw RackDocumentError.invalid("Ungültige Engine-Kennung.") }
        try PresetParameterSchema.validate(parameters, expected: family.soundIDs)
        if let patch = synthPatch { try patch.validate(); guard family == .tb303, patch.kind.descriptor == engine else { throw RackDocumentError.invalid("Synth-Patch und Engine passen nicht zusammen.") } }
        if let linn = linnDrumPatch { try linn.validate(); guard family == .tr909, linn.engine.descriptor == engine else { throw RackDocumentError.invalid("Linn-Drum-Patch und Engine passen nicht zusammen.") } }
        if family == .tb303 {
            guard kit == nil else { throw RackDocumentError.invalid("Ein 303-Preset enthält kein Drum-Kit.") }
        } else {
            guard let kit, kit.family == family else { throw RackDocumentError.invalid("Drum-Kit fehlt oder hat den falschen Typ.") }
            try kit.validate()
        }
    }
}
public struct RackSoundPreset: Codable, Equatable {
    public var effectsEngine: EngineDescriptor = .cxxEffects
    public var metadata: PresetMetadata
    /// Fixed order: TB-303 1, TB-303 2, TR-808, TR-909.
    public var instruments: [InstrumentSoundPreset]
    public var mixerEffects: [StoredParameter]
    public var mixerConfiguration: MixerConfiguration?
    public init(metadata: PresetMetadata, instruments: [InstrumentSoundPreset], mixerEffects: [StoredParameter]) {
        self.metadata = metadata; self.instruments = instruments; self.mixerEffects = mixerEffects
    }
    public func validate() throws {
        try metadata.validate()
        if let mixerConfiguration, !mixerConfiguration.isValid { throw RackDocumentError.invalid("Ungültige Kanal-Mischung.") }
        guard effectsEngine.isValid else { throw RackDocumentError.invalid("Ungültige Effekt-Engine.") }
        guard instruments.map(\.family) == [.tb303, .tb303, .tr808, .tr909] else { throw RackDocumentError.invalid("Ungültige Rack-Instrumente.") }
        for instrument in instruments { try instrument.validate() }
        try PresetParameterSchema.validate(mixerEffects, expected: PresetParameterSchema.mixerEffectsIDs)
        let values = Dictionary(uniqueKeysWithValues: mixerEffects.map { ($0.address, $0.value) })
        for group: [UInt32] in [[0x100d, 0x200d, 0x3021, 0x4022, 0x5001]] {
            guard mixerConfiguration != nil || group.filter({ values[$0] == 1 }).count <= 1 else { throw RackDocumentError.invalid("Mehrere exklusive Effektziele im Rack-Preset.") }
        }
    }
}
public enum PresetKind: String, Codable { case instrument, kit, rack }
public struct PresetDocument: Codable, Equatable {
    public var format = "Redbird.preset"
    public var version = 1
    public var kind: PresetKind
    public var instrument: InstrumentSoundPreset?
    public var kit: DrumKitManifest?
    public var synthPatch: SynthPatch?
    public var rack: RackSoundPreset?
    private init(kind: PresetKind) { self.kind = kind }
    public static func instrument(_ value: InstrumentSoundPreset) -> Self { var d = Self(kind: .instrument); d.instrument = value; return d }
    public static func kit(_ value: DrumKitManifest) -> Self { var d = Self(kind: .kit); d.format = "Redbird.kit"; d.kit = value; return d }
    public static func rack(_ value: RackSoundPreset) -> Self { var d = Self(kind: .rack); d.rack = value; if value.mixerConfiguration != nil { d.version=2 }; return d }
    public var kits: [DrumKitManifest] { [kit].compactMap { $0 } + [instrument?.kit].compactMap { $0 } + (rack?.instruments.compactMap(\.kit) ?? []) }
    public func validate() throws {
        guard ["Redbird.preset", "Redbird.kit", "Redbird338.preset"].contains(format), (format != "Redbird.kit" || kind == .kit), (version == 1 || (version == 2 && kind == .rack)),
              [instrument != nil, kit != nil, rack != nil].filter({ $0 }).count == 1 else { throw RackDocumentError.invalid("Unbekanntes oder mehrdeutiges Presetformat.") }
        if rack?.mixerConfiguration != nil, version<2 { throw RackDocumentError.invalid("Kanal-Mischung benötigt Presetversion2.") }
        switch kind {
        case .instrument: guard let instrument else { throw RackDocumentError.invalid("Instrument-Preset fehlt.") }; try instrument.validate()
        case .kit: guard let kit else { throw RackDocumentError.invalid("Kit fehlt.") }; try kit.validate()
        case .rack: guard let rack else { throw RackDocumentError.invalid("Rack-Preset fehlt.") }; try rack.validate()
        }
    }
}
public enum PresetParameterSchema {
    public static let originalIDs = ParameterID.allCases.filter { $0.nativeParameter != nil }
    public static let mixerEffectsIDs = originalIDs.filter { id in
        let a = UInt32(id.nativeParameter!.rawValue)
        return (0x1007..<0x2000).contains(a) || (0x2007..<0x3000).contains(a) || (0x301b..<0x4000).contains(a) || (0x401c..<0x5000).contains(a) || (0x5000..<0x6000).contains(a)
    }
    public static func validate(_ parameters: [StoredParameter], expected: [ParameterID]) throws {
        let ids = Dictionary(uniqueKeysWithValues: expected.map { (UInt32($0.nativeParameter!.rawValue), $0) })
        guard parameters.count == ids.count, Set(parameters.map(\.address)) == Set(ids.keys) else { throw RackDocumentError.invalid("Fehlende, doppelte oder unbekannte Preset-Parameter.") }
        for p in parameters {
            guard let id = ids[p.address], id.validated(p.value) == p.value else { throw RackDocumentError.invalid("Ungültiger Preset-Parameterwert.") }
            if id.nativeParameter!.isDiscrete, id != .fxPcfPattern, id != .fxDelaySteps {
                guard p.value == 0 || p.value == 1 else { throw RackDocumentError.invalid("Ungültiger Preset-Schalterwert.") }
            }
        }
    }
}
