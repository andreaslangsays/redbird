import Foundation

public enum SynthEngineKind: Int, Codable, CaseIterable, Identifiable, Sendable {
    case tb303, mini3, junoDCO, supersaw, fm2, wavetable
    public var id: Int { rawValue }
    public var title: String { ["Acid Bass", "Mini-3", "Juno DCO", "Supersaw", "FM 2", "Wavetable"][rawValue] }
    public var descriptor: EngineDescriptor { .init(id: ["redbird.cxx303", "redbird.mini3", "redbird.junodco", "redbird.supersaw", "redbird.fm2", "redbird.wavetable"][rawValue], version: 1) }
    public var shapeTitle: String { ["Shape", "Osc Mix", "Pulse Width", "Center Mix", "FM Ratio", "Wave Position"][rawValue] }
    public var spreadTitle: String { ["Spread", "Detune", "Sub Level", "Detune", "FM Index", "Sub Level"][rawValue] }
    public var motionTitle: String { ["Motion", "Osc 3 Level", "Chorus", "Stereo Width", "Harmonics", "Wave Motion"][rawValue] }
}
public struct SynthPatch: Codable, Equatable, Sendable {
    public var kind: SynthEngineKind = .tb303
    public var attack: Float = 0.01
    public var release: Float = 0.2
    public var sustain: Float = 0.75
    public var shape: Float = 0.5
    public var spread: Float = 0.35
    public var motion: Float = 0.3
    public init() {}
    public func validate() throws {
        guard [attack, release, sustain, shape, spread, motion].allSatisfy({ $0.isFinite && (0...1).contains($0) }) else { throw RackDocumentError.invalid("Ungültiger Synth-Patch.") }
    }
}
extension ParameterID {
    public var synthAddress: UInt32? {
        let start = ParameterID.s1Engine.rawValue
        guard rawValue >= start, rawValue <= ParameterID.s2Motion.rawValue else { return nil }
        let offset = rawValue - start
        return UInt32((offset < 7 ? 0x7100 : 0x7200) + offset % 7)
    }
    public var controlAddress: UInt32? { ((Self.customPCFIDs.contains(self) || mixerLocation != nil || Self.linnDrumIDs.contains(self)) ? globalSoundAddress : nil) ?? synthAddress ?? nativeParameter.map { UInt32($0.rawValue) } }
    public var isContinuousControl: Bool { if mixerLocation != nil { return true }; if self == .mixerEnabled { return false }; if Self.linnPanIDs.contains(self) || Self.linnExtraTuneIDs.contains(self) { return true }; if self == .d9Engine || Self.linnChipIDs.contains(self) { return false }; if Self.customPCFIDs.contains(self) { return self != .pcfMode && self != .customPcfBandpass }; return synthAddress != nil ? self != .s1Engine && self != .s2Engine : nativeParameter?.isDiscrete == false }
}
