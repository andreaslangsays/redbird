import Foundation
public enum ParameterID: UInt32, CaseIterable {
    case s1Tune
    case s1Cutoff
    case s1Resonance
    case s1EnvMod
    case s1Decay
    case s1Accent
    case s1Waveform
    case s1Volume
    case s1Pan
    case s1DelaySend
    case s1IsMixOn
    case s1DistOn
    case s1PcfOn
    case s1CompOn
    case s2Tune
    case s2Cutoff
    case s2Resonance
    case s2EnvMod
    case s2Decay
    case s2Accent
    case s2Waveform
    case s2Volume
    case s2Pan
    case s2DelaySend
    case s2IsMixOn
    case s2DistOn
    case s2PcfOn
    case s2CompOn
    case d8LtIsConga
    case d8MtIsConga
    case d8HtIsConga
    case d8RsIsClaves
    case d8CpIsMaracas
    case d8AccentLevel
    case d8BdTone
    case d8BdDecay
    case d8BdLevel
    case d8SdTune
    case d8SdSnappy
    case d8SdLevel
    case d8LtTune
    case d8LtLevel
    case d8MtTune
    case d8MtLevel
    case d8HtTune
    case d8HtLevel
    case d8RsLevel
    case d8CpLevel
    case d8CbLevel
    case d8CyTone
    case d8CyDecay
    case d8CyLevel
    case d8OhDecay
    case d8OhLevel
    case d8ChLevel
    case d8Volume
    case d8Pan
    case d8DelaySend
    case d8IsMixOn
    case d8DistOn
    case d8PcfOn
    case d8CompOn
    case d9AccentLevel
    case d9FlamTime
    case d9Bdtune
    case d9BdAttack
    case d9BdDecay
    case d9BdLevel
    case d9SdTune
    case d9SdTone
    case d9SdSnappy
    case d9SdLevel
    case d9LtTune
    case d9LtDecay
    case d9LtLevel
    case d9MtTune
    case d9MtDecay
    case d9MtLevel
    case d9HtTune
    case d9HtDecay
    case d9HtLevel
    case d9RsLevel
    case d9CpLevel
    case d9ChDecay
    case d9OhDecay
    case d9HhLevel
    case d9CcTune
    case d9CcLevel
    case d9RcTune
    case d9RcLevel
    case d9Volume
    case d9Pan
    case d9DelaySend
    case d9IsMixOn
    case d9DistOn
    case d9PcfOn
    case d9CompOn
    case fxMasterVolume
    case fxMasterCompOn
    case fxPcfOn
    case fxPcfPattern
    case fxPcfIsBP
    case fxPcfFreq
    case fxPcfQ
    case fxPcfAmt
    case fxPcfDec
    case fxDelayOn
    case fxDelaySteps
    case fxDelayIsTriplet
    case fxDelayFeedback
    case fxDelayPan
    case fxDistOn
    case fxDistAmount
    case fxDistShape
    case fxCompOn
    case fxCompRatio
    case fxCompThres
    case tempo
    case shuffle
    case trim303One, trim303Two, trim808, trim909
    case s1Engine, s1Attack, s1Release, s1Sustain, s1Shape, s1Spread, s1Motion
    case s2Engine, s2Attack, s2Release, s2Sustain, s2Shape, s2Spread, s2Motion
    case trimEngine303, trimEngineMini3, trimEngineJunoDCO, trimEngineSupersaw, trimEngineFM2, trimEngineWavetable
    case peakProtection
    case slopeEngine303, slopeEngineMini3, slopeEngineJunoDCO, slopeEngineSupersaw, slopeEngineFM2, slopeEngineWavetable
    case resonanceEngine303, resonanceEngineMini3, resonanceEngineJunoDCO, resonanceEngineSupersaw, resonanceEngineFM2, resonanceEngineWavetable
    case pcfMode, customPcfFrequency, customPcfResonance, customPcfAmount, customPcfSmoothing, customPcfMaxOpening, customPcfMaxResonance, customPcfBandpass
    case mixerEnabled
    case s1DistMix, s1PcfMix, s1CompMix, s2DistMix, s2PcfMix, s2CompMix
    case d8DistMix, d8PcfMix, d8CompMix, d9DistMix, d9PcfMix, d9CompMix
    case waveSkew303, waveSkewMini3, waveSkewJunoDCO, waveSkewSupersaw, waveSkewFM2, waveSkewWavetable
    case analogDrift303, analogDriftMini3, analogDriftJunoDCO, analogDriftSupersaw, analogDriftFM2, analogDriftWavetable
    case filterOrder303, filterOrderMini3, filterOrderJunoDCO, filterOrderSupersaw, filterOrderFM2, filterOrderWavetable
    case lfoRateJunoDCO, lfoRateWavetable
    case d9Engine
    case d9LinnPanBD, d9LinnPanSD, d9LinnPanLT, d9LinnPanMT, d9LinnPanHT, d9LinnPanRS, d9LinnPanCP, d9LinnPanHH, d9LinnPanCR, d9LinnPanRD
    case d9LinnTuneRS, d9LinnTuneCP, d9LinnTuneHH
    case d9LinnChipBD, d9LinnChipSD, d9LinnChipLT, d9LinnChipMT, d9LinnChipHT, d9LinnChipRS, d9LinnChipCP, d9LinnChipHH, d9LinnChipCR, d9LinnChipRD
    public static let linnPanIDs: [ParameterID] = [
        .d9LinnPanBD, .d9LinnPanSD, .d9LinnPanLT, .d9LinnPanMT, .d9LinnPanHT,
        .d9LinnPanRS, .d9LinnPanCP, .d9LinnPanHH, .d9LinnPanCR, .d9LinnPanRD
    ]
    public static let linnExtraTuneIDs: [ParameterID] = [.d9LinnTuneRS, .d9LinnTuneCP, .d9LinnTuneHH]
    public static let linnChipIDs: [ParameterID] = [
        .d9LinnChipBD, .d9LinnChipSD, .d9LinnChipLT, .d9LinnChipMT, .d9LinnChipHT,
        .d9LinnChipRS, .d9LinnChipCP, .d9LinnChipHH, .d9LinnChipCR, .d9LinnChipRD
    ]
    public static let linnDrumIDs: [ParameterID] = [.d9Engine] + linnPanIDs + linnExtraTuneIDs + linnChipIDs
    public static let lfoRateIDs: [ParameterID] = [.lfoRateJunoDCO, .lfoRateWavetable]
    public static let customPCFIDs: [ParameterID] = [.pcfMode,.customPcfFrequency,.customPcfResonance,.customPcfAmount,.customPcfSmoothing,.customPcfMaxOpening,.customPcfMaxResonance,.customPcfBandpass]
    public static let filterSlopeIDs: [ParameterID] = [.slopeEngine303, .slopeEngineMini3, .slopeEngineJunoDCO, .slopeEngineSupersaw, .slopeEngineFM2, .slopeEngineWavetable]
    public static let resonanceScaleIDs: [ParameterID] = [.resonanceEngine303, .resonanceEngineMini3, .resonanceEngineJunoDCO, .resonanceEngineSupersaw, .resonanceEngineFM2, .resonanceEngineWavetable]
    public static let waveSkewIDs: [ParameterID] = [.waveSkew303, .waveSkewMini3, .waveSkewJunoDCO, .waveSkewSupersaw, .waveSkewFM2, .waveSkewWavetable]
    public static let analogDriftIDs: [ParameterID] = [.analogDrift303, .analogDriftMini3, .analogDriftJunoDCO, .analogDriftSupersaw, .analogDriftFM2, .analogDriftWavetable]
    public static let filterOrderIDs: [ParameterID] = [.filterOrder303, .filterOrderMini3, .filterOrderJunoDCO, .filterOrderSupersaw, .filterOrderFM2, .filterOrderWavetable]
    public var globalSoundAddress: UInt32? {
        if self == .mixerEnabled { return 0x7400 }
        if let location=mixerLocation { return 0x7410+UInt32(location.unit*16+location.effect.rawValue) }
        if let i = Self.customPCFIDs.firstIndex(of: self) { return 0x7300 + UInt32(i) }
        if self == .peakProtection { return 0x7020 }
        if let index = Self.filterSlopeIDs.firstIndex(of: self) { return 0x7030 + UInt32(index) }
        if let index = Self.resonanceScaleIDs.firstIndex(of: self) { return 0x7040 + UInt32(index) }
        if let index = Self.waveSkewIDs.firstIndex(of: self) { return 0x7050 + UInt32(index) }
        if let index = Self.analogDriftIDs.firstIndex(of: self) { return 0x7060 + UInt32(index) }
        if let index = Self.filterOrderIDs.firstIndex(of: self) { return 0x7070 + UInt32(index) }
        if self == .lfoRateJunoDCO { return 0x7082 }
        if self == .lfoRateWavetable { return 0x7085 }
        if self == .d9Engine { return 0x7500 }
        if let index = Self.linnPanIDs.firstIndex(of: self) { return 0x7510 + UInt32(index) }
        if let index = Self.linnExtraTuneIDs.firstIndex(of: self) { return 0x7520 + UInt32(index) }
        if let index = Self.linnChipIDs.firstIndex(of: self) { return 0x7530 + UInt32(index) }
        return nil
    }
    public static let engineTrimIDs: [ParameterID] = [
        .trimEngine303, .trimEngineMini3, .trimEngineJunoDCO,
        .trimEngineSupersaw, .trimEngineFM2, .trimEngineWavetable
    ]
    public func validated(_ value: Float) -> Float? {
        guard value.isFinite else { return nil }
        if Self.lfoRateIDs.contains(self) { return max(0.25, min(4, value)) }
        if Self.waveSkewIDs.contains(self) { return max(-1, min(1, value)) }
        if Self.filterOrderIDs.contains(self) { return value >= 0.5 ? 1 : 0 }
        if Self.filterSlopeIDs.contains(self) { return value < 18 ? 12 : 24 }
        if Self.resonanceScaleIDs.contains(self) { return max(0, min(1.5, value)) }
        if Self.linnChipIDs.contains(self) { return max(0, min(Float(LinnDrumCatalog.chips.count), value.rounded())) }
        switch self {
        case .d9Engine: return max(0, min(3, value.rounded()))
        case .mixerEnabled, .pcfMode, .customPcfBandpass: return value >= 0.5 ? 1 : 0
        case .trim303One, .trim303Two, .trim808, .trim909,
             .trimEngine303, .trimEngineMini3, .trimEngineJunoDCO,
             .trimEngineSupersaw, .trimEngineFM2, .trimEngineWavetable:
            return max(-12, min(12, value))
        case .s1Engine, .s2Engine: return max(0, min(5, value.rounded()))
        case .tempo: return max(20, min(240, value))
        case .fxDelaySteps: return max(1, min(16, value.rounded()))
        case .fxPcfPattern: return max(0, min(54, value.rounded()))
        default: return max(0, min(1, value))
        }
    }
}
