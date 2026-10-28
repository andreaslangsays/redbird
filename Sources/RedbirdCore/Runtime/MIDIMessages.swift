import Foundation

public enum MIDIMessage: Equatable, Sendable {
    case noteOn(channel: Int, note: UInt8, velocity: UInt8)
    case noteOff(channel: Int, note: UInt8)
    case controlChange(channel: Int, controller: UInt8, value: UInt8)
    public var channel: Int {
        switch self { case let .noteOn(c, _, _), let .noteOff(c, _), let .controlChange(c, _, _): return c }
    }
    public static func decode(status: UInt8, data1: UInt8, data2: UInt8) -> MIDIMessage? {
        guard data1 < 128, data2 < 128 else { return nil }
        let channel = Int(status & 15) + 1
        switch status & 0xF0 {
        case 0x90: return data2 == 0 ? .noteOff(channel: channel, note: data1) : .noteOn(channel: channel, note: data1, velocity: data2)
        case 0x80: return .noteOff(channel: channel, note: data1)
        case 0xB0: return .controlChange(channel: channel, controller: data1, value: data2)
        default: return nil
        }
    }
}
public enum MIDIEncoderMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case absolute, relative1, relative2, relative3
    public var id: String { rawValue }
    public var title: String {
        switch self { case .absolute: return "Absolut"; case .relative1: return "Relativ 1 (63/65)"; case .relative2: return "Relativ 2 (127/1)"; case .relative3: return "Relativ 3 (15/17)" }
    }
    public func normalizedValue(raw: UInt8, current: Float) -> Float {
        guard raw < 128 else { return current }
        if self == .absolute { return Float(raw) / 127 }
        // Arturia sends neutral zero between relative increments; never interpret it as a jump.
        let delta: Int
        switch self {
        case .relative1: delta = (61...67).contains(raw) ? Int(raw) - 64 : 0
        case .relative2: delta = (125...127).contains(raw) ? Int(raw) - 128 : (1...3).contains(raw) ? Int(raw) : 0
        case .relative3: delta = (13...19).contains(raw) ? Int(raw) - 16 : 0
        case .absolute: delta = 0
        }
        return min(1, max(0, current + Float(delta) / 127))
    }
}
public struct MIDIParameterMapping: Codable, Equatable, Identifiable {
    public var channel: Int
    public var controller: UInt8
    public var parameterAddress: UInt32
    public var mode: MIDIEncoderMode
    public var id: UInt32 { parameterAddress }
    public var instrument: Int? { MIDIConfiguration.parameterUnit(parameterAddress) }
    public init(channel: Int, controller: UInt8, parameterAddress: UInt32, mode: MIDIEncoderMode = .absolute) {
        self.channel = channel; self.controller = controller; self.parameterAddress = parameterAddress; self.mode = mode
    }
}
public enum MIDIDrumLayout: String, Codable, CaseIterable { case pads, gm }
public enum MIDIPatternTriggerTarget: String, Codable, CaseIterable, Identifiable, Sendable {
    case off, activeUnit, allUnits
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .off: return "Aus"
        case .activeUnit: return "Aktives MIDI-Ziel"
        case .allUnits: return "Alle 4 Instrumente"
        }
    }
}
public struct MIDIConfiguration: Codable, Equatable {
    public var enabled = true
    public var controlsFollowTarget = true
    /// nil selects MiniLab automatically, otherwise the first available source.
    public var sourceID: Int32?
    public var noteTarget = 0
    public var drumLayout: MIDIDrumLayout = .pads
    public var padBaseNote = 36
    public var patternTriggerTarget: MIDIPatternTriggerTarget = .off
    /// 0 follows the main input channel filter; 1...16 selects a dedicated pad channel.
    public var patternTriggerChannel = 10
    public var patternTriggerBaseNote: UInt8 = 36
    public var mappings: [MIDIParameterMapping] = []
    public init() {}
    private enum CodingKeys: String, CodingKey { case enabled, controlsFollowTarget, sourceID, noteTarget, drumLayout, padBaseNote, mappings, patternTriggerTarget, patternTriggerChannel, patternTriggerBaseNote }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        controlsFollowTarget = try c.decodeIfPresent(Bool.self, forKey: .controlsFollowTarget) ?? true
        sourceID = try c.decodeIfPresent(Int32.self, forKey: .sourceID)
        noteTarget = try c.decodeIfPresent(Int.self, forKey: .noteTarget) ?? 0
        drumLayout = try c.decodeIfPresent(MIDIDrumLayout.self, forKey: .drumLayout) ?? .pads
        padBaseNote = try c.decodeIfPresent(Int.self, forKey: .padBaseNote) ?? 36
        mappings = try c.decodeIfPresent([MIDIParameterMapping].self, forKey: .mappings) ?? []
        patternTriggerTarget = try c.decodeIfPresent(MIDIPatternTriggerTarget.self, forKey: .patternTriggerTarget) ?? .off
        patternTriggerChannel = try c.decodeIfPresent(Int.self, forKey: .patternTriggerChannel) ?? 10
        patternTriggerBaseNote = try c.decodeIfPresent(UInt8.self, forKey: .patternTriggerBaseNote) ?? 36
    }
    public static func parameterUnit(_ address: UInt32) -> Int? {
        if (0x7410...0x7442).contains(address) { let offset=address-0x7410; if offset%16<3 { return Int(offset/16) } }
        if (0x7100...0x7106).contains(address) { return 0 }; if (0x7200...0x7206).contains(address) { return 1 }
        let group = address >> 12
        return (1...4).contains(group) ? Int(group - 1) : nil
    }
    public var isValid: Bool {
        let known = Set(ParameterID.allCases.compactMap { id -> UInt32? in
            guard id.isContinuousControl else { return nil }; return id.controlAddress
        })
        return (0..<4).contains(noteTarget) && (0...117).contains(padBaseNote) && mappings.count <= known.count
            && (0...16).contains(patternTriggerChannel) && patternTriggerBaseNote <= 116
            && Set(mappings.map(\.parameterAddress)).count == mappings.count
            && mappings.allSatisfy { (0...16).contains($0.channel) && $0.controller < 120 && $0.controller != 64 && known.contains($0.parameterAddress) }
    }
    public func drumInstrument(note: UInt8, unit: Int) -> Int? {
        if drumLayout == .pads { let i = Int(note) - padBaseNote + 1; return (1...11).contains(i) ? i : nil }
        switch note {
        case 35, 36: return 1
        case 38, 40: return 2
        case 41, 43: return 3
        case 45, 47: return 4
        case 48, 50: return 5
        case 37: return 6
        case 39: return 7
        case 42, 44: return unit == 2 ? 11 : 8
        case 46: return unit == 2 ? 10 : 9
        case 49, 57: return unit == 2 ? 9 : 10
        case 51, 59: return unit == 2 ? 9 : 11
        case 56: return unit == 2 ? 8 : nil
        default: return nil
        }
    }
}
