import Foundation

public struct NormalizedControlRange: Codable, Equatable {
    public var minimum: Float
    public var maximum: Float
    public init(minimum: Float = 0, maximum: Float = 1) { self.minimum = minimum; self.maximum = maximum }
    public var isValid: Bool { minimum.isFinite && maximum.isFinite && minimum >= 0 && maximum <= 1 && minimum < maximum }
    public func clamp(_ value: Float) -> Float { value.isFinite ? min(maximum, max(minimum, value)) : minimum }
}

public struct SynthEngineCharacter: Codable, Equatable {
    public var waveSkew: Float = 0
    public var analogDrift: Float = 0
    public var filterAfterVCA = false
    public var lfoRate: Float = 1

    public init() {}

    public var isValid: Bool {
        waveSkew.isFinite && (-1...1).contains(waveSkew)
        && analogDrift.isFinite && (0...1).contains(analogDrift)
        && lfoRate.isFinite && (0.25...4).contains(lfoRate)
    }
}

/// Global preferences are intentionally separate from rack/song documents.
public struct SettingsProfile: Codable, Equatable {
    public var version = 1
    public var unitTrims: [Float] = [0, 0, 3, 0]
    public var peakProtection: Float = 0.5
    public var synthFilterSlopes: [Int] = Array(repeating: 24, count: 6)
    public var synthResonanceScales: [Float] = Array(repeating: 1, count: 6)
    public var synthCharacters = Array(repeating: SynthEngineCharacter(), count: SynthEngineKind.allCases.count)
    public var engineTrims: [Float] = [0, 0, 0, 0, 0, 0]
    // Tune, cutoff, resonance, envelope modulation, decay, accent; both TB-303s.
    public var bassRanges = Array(repeating: NormalizedControlRange(), count: 6)
    /// Independent starting octaves for the two standalone computer-keyboard targets.
    public var computerKeyboardOctaves = [2,3]
    /// 0 = all channels.
    public var midiChannel = 0
    public var midi = MIDIConfiguration()
    public init() {}
    private enum CodingKeys: String, CodingKey { case computerKeyboardOctaves, version, unitTrims, engineTrims, bassRanges, midiChannel, midi, peakProtection, synthFilterSlopes, synthResonanceScales, synthCharacters }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        unitTrims = try c.decode([Float].self, forKey: .unitTrims)
        engineTrims = try c.decodeIfPresent([Float].self, forKey: .engineTrims) ?? Array(repeating: 0, count: 6)
        peakProtection = try c.decodeIfPresent(Float.self, forKey: .peakProtection) ?? 0.5
        synthFilterSlopes = try c.decodeIfPresent([Int].self, forKey: .synthFilterSlopes) ?? Array(repeating: 24, count: 6)
        synthResonanceScales = try c.decodeIfPresent([Float].self, forKey: .synthResonanceScales) ?? Array(repeating: 1, count: 6)
        synthCharacters = try c.decodeIfPresent([SynthEngineCharacter].self, forKey: .synthCharacters) ?? synthCharacters
        bassRanges = try c.decode([NormalizedControlRange].self, forKey: .bassRanges)
        computerKeyboardOctaves = try c.decodeIfPresent([Int].self,forKey:.computerKeyboardOctaves) ?? [2,3]
        midiChannel = try c.decode(Int.self, forKey: .midiChannel)
        midi = try c.decodeIfPresent(MIDIConfiguration.self, forKey: .midi) ?? .init()
    }
    public var isValid: Bool {
        computerKeyboardOctaves.count == 2 && computerKeyboardOctaves.allSatisfy { (1...8).contains($0) }
        && midi.isValid && version == 1 && unitTrims.count == 4 && unitTrims.allSatisfy { $0.isFinite && (-12...12).contains($0) }
        && engineTrims.count == 6 && engineTrims.allSatisfy { $0.isFinite && (-12...12).contains($0) }
        && peakProtection.isFinite && (0...1).contains(peakProtection)
        && synthFilterSlopes.count == 6 && synthFilterSlopes.allSatisfy { $0 == 12 || $0 == 24 }
        && synthResonanceScales.count == 6 && synthResonanceScales.allSatisfy { $0.isFinite && (0...1.5).contains($0) }
        && synthCharacters.count == SynthEngineKind.allCases.count && synthCharacters.allSatisfy(\.isValid)
        && bassRanges.count == 6 && bassRanges.allSatisfy(\.isValid) && (0...16).contains(midiChannel)
    }
}
