import AudioToolbox

extension ParameterID {
    /// Public automation addresses remain compatible with native control IDs.
    public var audioUnitAddress: AUParameterAddress {
        if let address = globalSoundAddress { return UInt64(address) }
        if rawValue >= ParameterID.trimEngine303.rawValue && rawValue <= ParameterID.trimEngineWavetable.rawValue {
            return UInt64(0x7010 + rawValue - ParameterID.trimEngine303.rawValue)
        }
        return controlAddress.map(UInt64.init) ?? UInt64(0x7000 + rawValue - ParameterID.trim303One.rawValue)
    }
    var isExclusiveRoute: Bool {
        switch self {
        case .s1CompOn, .s2CompOn, .d8CompOn, .d9CompOn, .fxMasterCompOn:
            return true
        default:
            return false
        }
    }
    func auValidated(_ value: Float) -> Float? {
        guard let v = validated(value) else { return nil }
        if isExclusiveRoute || self == .s1PcfOn || self == .s2PcfOn || self == .d8PcfOn || self == .d9PcfOn { return v.rounded() }
        return v
    }
    func auSongValue(_ value: Float) -> Float {
        if nativeParameter?.isDiscrete == true && auRange == 0...1 { return value >= 0.5 ? 1 : 0 }
        return value
    }
    var auDefault: Float {
        if let p = nativeParameter { return p.defaultValue }
        if mixerLocation != nil { return 1 }
        if Self.filterSlopeIDs.contains(self) { return 24 }
        if Self.resonanceScaleIDs.contains(self) || Self.lfoRateIDs.contains(self) { return 1 }
        if self == .peakProtection { return 0.5 }
        if Self.customPCFIDs.contains(self) { return PCFConfiguration().parameterValue(self) }
        if Self.linnPanIDs.contains(self) || Self.linnExtraTuneIDs.contains(self) { return 0.5 }
        switch self {
        case .s1Attack, .s2Attack: return 0.01
        case .s1Release, .s2Release: return 0.2
        case .s1Sustain, .s2Sustain: return 0.75
        case .s1Shape, .s2Shape: return 0.5
        case .s1Spread, .s2Spread: return 0.35
        case .s1Motion, .s2Motion: return 0.3
        default: return 0
        }
    }
    var auRange: ClosedRange<Float> {
        if Self.lfoRateIDs.contains(self) { return 0.25...4 }
        if Self.waveSkewIDs.contains(self) { return -1...1 }
        if Self.filterSlopeIDs.contains(self) { return 12...24 }
        if Self.resonanceScaleIDs.contains(self) { return 0...1.5 }
        if Self.linnChipIDs.contains(self) { return 0...Float(max(1, LinnDrumCatalog.chips.count)) }
        switch self {
        case .d9Engine: return 0...3
        case .tempo: return 20...240
        case .trim303One, .trim303Two, .trim808, .trim909,
             .trimEngine303, .trimEngineMini3, .trimEngineJunoDCO,
             .trimEngineSupersaw, .trimEngineFM2, .trimEngineWavetable: return -12...12
        case .fxDelaySteps: return 1...16
        case .fxPcfPattern: return 0...54
        case .s1Engine, .s2Engine: return 0...5
        default: return 0...1
        }
    }
}
