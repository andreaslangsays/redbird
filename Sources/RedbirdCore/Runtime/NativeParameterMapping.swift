import RedbirdReferenceDSP

extension ParameterID {
    public var nativeParameter: DSPParameter? {
        switch self {
        case .lfoRateJunoDCO, .lfoRateWavetable: return nil
        case .d9Engine,
             .d9LinnPanBD, .d9LinnPanSD, .d9LinnPanLT, .d9LinnPanMT, .d9LinnPanHT,
             .d9LinnPanRS, .d9LinnPanCP, .d9LinnPanHH, .d9LinnPanCR, .d9LinnPanRD,
             .d9LinnTuneRS, .d9LinnTuneCP, .d9LinnTuneHH,
             .d9LinnChipBD, .d9LinnChipSD, .d9LinnChipLT, .d9LinnChipMT, .d9LinnChipHT,
             .d9LinnChipRS, .d9LinnChipCP, .d9LinnChipHH, .d9LinnChipCR, .d9LinnChipRD: return nil
        case .waveSkew303, .waveSkewMini3, .waveSkewJunoDCO, .waveSkewSupersaw, .waveSkewFM2, .waveSkewWavetable: return nil
        case .analogDrift303, .analogDriftMini3, .analogDriftJunoDCO, .analogDriftSupersaw, .analogDriftFM2, .analogDriftWavetable: return nil
        case .filterOrder303, .filterOrderMini3, .filterOrderJunoDCO, .filterOrderSupersaw, .filterOrderFM2, .filterOrderWavetable: return nil

        case .mixerEnabled,.s1DistMix,.s1PcfMix,.s1CompMix,.s2DistMix,.s2PcfMix,.s2CompMix,.d8DistMix,.d8PcfMix,.d8CompMix,.d9DistMix,.d9PcfMix,.d9CompMix: return nil
        case .pcfMode, .customPcfFrequency, .customPcfResonance, .customPcfAmount, .customPcfSmoothing, .customPcfMaxOpening, .customPcfMaxResonance, .customPcfBandpass, .peakProtection, .slopeEngine303, .slopeEngineMini3, .slopeEngineJunoDCO, .slopeEngineSupersaw, .slopeEngineFM2, .slopeEngineWavetable,
             .resonanceEngine303, .resonanceEngineMini3, .resonanceEngineJunoDCO, .resonanceEngineSupersaw, .resonanceEngineFM2, .resonanceEngineWavetable: return nil
        case .s1Engine, .s1Attack, .s1Release, .s1Sustain, .s1Shape, .s1Spread, .s1Motion, .s2Engine, .s2Attack, .s2Release, .s2Sustain, .s2Shape, .s2Spread, .s2Motion: return nil
        case .trim303One, .trim303Two, .trim808, .trim909,
             .trimEngine303, .trimEngineMini3, .trimEngineJunoDCO,
             .trimEngineSupersaw, .trimEngineFM2, .trimEngineWavetable: return nil
        case .s1Tune: return .s1Tune
        case .s1Cutoff: return .s1Cutoff
        case .s1Resonance: return .s1Resonance
        case .s1EnvMod: return .s1EnvMod
        case .s1Decay: return .s1Decay
        case .s1Accent: return .s1Accent
        case .s1Waveform: return .s1Waveform
        case .s1Volume: return .s1Volume
        case .s1Pan: return .s1Pan
        case .s1DelaySend: return .s1DelaySend
        case .s1IsMixOn: return .s1IsMixOn
        case .s1DistOn: return .s1DistOn
        case .s1PcfOn: return .s1PcfOn
        case .s1CompOn: return .s1CompOn
        case .s2Tune: return .s2Tune
        case .s2Cutoff: return .s2Cutoff
        case .s2Resonance: return .s2Resonance
        case .s2EnvMod: return .s2EnvMod
        case .s2Decay: return .s2Decay
        case .s2Accent: return .s2Accent
        case .s2Waveform: return .s2Waveform
        case .s2Volume: return .s2Volume
        case .s2Pan: return .s2Pan
        case .s2DelaySend: return .s2DelaySend
        case .s2IsMixOn: return .s2IsMixOn
        case .s2DistOn: return .s2DistOn
        case .s2PcfOn: return .s2PcfOn
        case .s2CompOn: return .s2CompOn
        case .d8LtIsConga: return .d8LtIsConga
        case .d8MtIsConga: return .d8MtIsConga
        case .d8HtIsConga: return .d8HtIsConga
        case .d8RsIsClaves: return .d8RsIsClaves
        case .d8CpIsMaracas: return .d8CpIsMaracas
        case .d8AccentLevel: return .d8AccentLevel
        case .d8BdTone: return .d8BdTone
        case .d8BdDecay: return .d8BdDecay
        case .d8BdLevel: return .d8BdLevel
        case .d8SdTune: return .d8SdTune
        case .d8SdSnappy: return .d8SdSnappy
        case .d8SdLevel: return .d8SdLevel
        case .d8LtTune: return .d8LtTune
        case .d8LtLevel: return .d8LtLevel
        case .d8MtTune: return .d8MtTune
        case .d8MtLevel: return .d8MtLevel
        case .d8HtTune: return .d8HtTune
        case .d8HtLevel: return .d8HtLevel
        case .d8RsLevel: return .d8RsLevel
        case .d8CpLevel: return .d8CpLevel
        case .d8CbLevel: return .d8CbLevel
        case .d8CyTone: return .d8CyTone
        case .d8CyDecay: return .d8CyDecay
        case .d8CyLevel: return .d8CyLevel
        case .d8OhDecay: return .d8OhDecay
        case .d8OhLevel: return .d8OhLevel
        case .d8ChLevel: return .d8ChLevel
        case .d8Volume: return .d8Volume
        case .d8Pan: return .d8Pan
        case .d8DelaySend: return .d8DelaySend
        case .d8IsMixOn: return .d8IsMixOn
        case .d8DistOn: return .d8DistOn
        case .d8PcfOn: return .d8PcfOn
        case .d8CompOn: return .d8CompOn
        case .d9AccentLevel: return .d9AccentLevel
        case .d9FlamTime: return .d9FlamTime
        case .d9Bdtune: return .d9Bdtune
        case .d9BdAttack: return .d9BdAttack
        case .d9BdDecay: return .d9BdDecay
        case .d9BdLevel: return .d9BdLevel
        case .d9SdTune: return .d9SdTune
        case .d9SdTone: return .d9SdTone
        case .d9SdSnappy: return .d9SdSnappy
        case .d9SdLevel: return .d9SdLevel
        case .d9LtTune: return .d9LtTune
        case .d9LtDecay: return .d9LtDecay
        case .d9LtLevel: return .d9LtLevel
        case .d9MtTune: return .d9MtTune
        case .d9MtDecay: return .d9MtDecay
        case .d9MtLevel: return .d9MtLevel
        case .d9HtTune: return .d9HtTune
        case .d9HtDecay: return .d9HtDecay
        case .d9HtLevel: return .d9HtLevel
        case .d9RsLevel: return .d9RsLevel
        case .d9CpLevel: return .d9CpLevel
        case .d9ChDecay: return .d9ChDecay
        case .d9OhDecay: return .d9OhDecay
        case .d9HhLevel: return .d9HhLevel
        case .d9CcTune: return .d9CcTune
        case .d9CcLevel: return .d9CcLevel
        case .d9RcTune: return .d9RcTune
        case .d9RcLevel: return .d9RcLevel
        case .d9Volume: return .d9Volume
        case .d9Pan: return .d9Pan
        case .d9DelaySend: return .d9DelaySend
        case .d9IsMixOn: return .d9IsMixOn
        case .d9DistOn: return .d9DistOn
        case .d9PcfOn: return .d9PcfOn
        case .d9CompOn: return .d9CompOn
        case .fxMasterVolume: return .fxMasterVolume
        case .fxMasterCompOn: return .fxMasterCompOn
        case .fxPcfOn: return .fxPcfOn
        case .fxPcfPattern: return .fxPcfPattern
        case .fxPcfIsBP: return .fxPcfIsBP
        case .fxPcfFreq: return .fxPcfFreq
        case .fxPcfQ: return .fxPcfQ
        case .fxPcfAmt: return .fxPcfAmt
        case .fxPcfDec: return .fxPcfDec
        case .fxDelayOn: return .fxDelayOn
        case .fxDelaySteps: return .fxDelaySteps
        case .fxDelayIsTriplet: return .fxDelayIsTriplet
        case .fxDelayFeedback: return .fxDelayFeedback
        case .fxDelayPan: return .fxDelayPan
        case .fxDistOn: return .fxDistOn
        case .fxDistAmount: return .fxDistAmount
        case .fxDistShape: return .fxDistShape
        case .fxCompOn: return .fxCompOn
        case .fxCompRatio: return .fxCompRatio
        case .fxCompThres: return .fxCompThres
        case .tempo: return .tempo
        case .shuffle: return .shuffle
        }
    }
}
