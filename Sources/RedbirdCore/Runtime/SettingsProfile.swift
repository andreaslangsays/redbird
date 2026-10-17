import Foundation

public struct NormalizedControlRange: Codable, Equatable {
    public var minimum: Float
    public var maximum: Float
    public init(minimum: Float = 0, maximum: Float = 1) { self.minimum = minimum; self.maximum = maximum }
    public var isValid: Bool { minimum.isFinite && maximum.isFinite && minimum >= 0 && maximum <= 1 && minimum < maximum }
    public func clamp(_ value: Float) -> Float { value.isFinite ? min(maximum, max(minimum, value)) : minimum }
}

/// Global preferences are intentionally separate from rack/song documents.
public struct SettingsProfile: Codable, Equatable {
    public var version = 1
    public var unitTrims: [Float] = [0, 0, 3, 0]
    public var engineTrims: [Float] = [0, 0, 0, 0, 0, 0]
    // Tune, cutoff, resonance, envelope modulation, decay, accent; both TB-303s.
    public var bassRanges = Array(repeating: NormalizedControlRange(), count: 6)
    /// 0 = all channels.
    public var midiChannel = 0
    public var midi = MIDIConfiguration()
    public init() {}
    private enum CodingKeys: String, CodingKey { case version, unitTrims, engineTrims, bassRanges, midiChannel, midi }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        unitTrims = try c.decode([Float].self, forKey: .unitTrims)
        engineTrims = try c.decodeIfPresent([Float].self, forKey: .engineTrims) ?? Array(repeating: 0, count: 6)
        bassRanges = try c.decode([NormalizedControlRange].self, forKey: .bassRanges)
        midiChannel = try c.decode(Int.self, forKey: .midiChannel)
        midi = try c.decodeIfPresent(MIDIConfiguration.self, forKey: .midi) ?? .init()
    }
    public var isValid: Bool {
        midi.isValid && version == 1 && unitTrims.count == 4 && unitTrims.allSatisfy { $0.isFinite && (-12...12).contains($0) }
        && engineTrims.count == 6 && engineTrims.allSatisfy { $0.isFinite && (-12...12).contains($0) }
        && bassRanges.count == 6 && bassRanges.allSatisfy(\.isValid) && (0...16).contains(midiChannel)
    }
}
