public enum DSPParameter: UInt64, CaseIterable, Codable {
    case s1Tune = 0x1000
    case s1Cutoff = 0x1001
    case s1Resonance = 0x1002
    case s1EnvMod = 0x1003
    case s1Decay = 0x1004
    case s1Accent = 0x1005
    case s1Waveform = 0x1006
    case s1Volume = 0x1007
    case s1Pan = 0x1008
    case s1DelaySend = 0x1009
    case s1IsMixOn = 0x100a
    case s1DistOn = 0x100b
    case s1PcfOn = 0x100c
    case s1CompOn = 0x100d
    case s2Tune = 0x2000
    case s2Cutoff = 0x2001
    case s2Resonance = 0x2002
    case s2EnvMod = 0x2003
    case s2Decay = 0x2004
    case s2Accent = 0x2005
    case s2Waveform = 0x2006
    case s2Volume = 0x2007
    case s2Pan = 0x2008
    case s2DelaySend = 0x2009
    case s2IsMixOn = 0x200a
    case s2DistOn = 0x200b
    case s2PcfOn = 0x200c
    case s2CompOn = 0x200d
    case d8LtIsConga = 0x3000
    case d8MtIsConga = 0x3001
    case d8HtIsConga = 0x3002
    case d8RsIsClaves = 0x3003
    case d8CpIsMaracas = 0x3004
    case d8AccentLevel = 0x3005
    case d8BdTone = 0x3006
    case d8BdDecay = 0x3007
    case d8BdLevel = 0x3008
    case d8SdTune = 0x3009
    case d8SdSnappy = 0x300a
    case d8SdLevel = 0x300b
    case d8LtTune = 0x300c
    case d8LtLevel = 0x300d
    case d8MtTune = 0x300e
    case d8MtLevel = 0x300f
    case d8HtTune = 0x3010
    case d8HtLevel = 0x3011
    case d8RsLevel = 0x3012
    case d8CpLevel = 0x3013
    case d8CbLevel = 0x3014
    case d8CyTone = 0x3015
    case d8CyDecay = 0x3016
    case d8CyLevel = 0x3017
    case d8OhDecay = 0x3018
    case d8OhLevel = 0x3019
    case d8ChLevel = 0x301a
    case d8Volume = 0x301b
    case d8Pan = 0x301c
    case d8DelaySend = 0x301d
    case d8IsMixOn = 0x301e
    case d8DistOn = 0x301f
    case d8PcfOn = 0x3020
    case d8CompOn = 0x3021
    case d9AccentLevel = 0x4000
    case d9FlamTime = 0x4001
    case d9Bdtune = 0x4002
    case d9BdAttack = 0x4003
    case d9BdDecay = 0x4004
    case d9BdLevel = 0x4005
    case d9SdTune = 0x4006
    case d9SdTone = 0x4007
    case d9SdSnappy = 0x4008
    case d9SdLevel = 0x4009
    case d9LtTune = 0x400a
    case d9LtDecay = 0x400b
    case d9LtLevel = 0x400c
    case d9MtTune = 0x400d
    case d9MtDecay = 0x400e
    case d9MtLevel = 0x400f
    case d9HtTune = 0x4010
    case d9HtDecay = 0x4011
    case d9HtLevel = 0x4012
    case d9RsLevel = 0x4013
    case d9CpLevel = 0x4014
    case d9ChDecay = 0x4015
    case d9OhDecay = 0x4016
    case d9HhLevel = 0x4017
    case d9CcTune = 0x4018
    case d9CcLevel = 0x4019
    case d9RcTune = 0x401a
    case d9RcLevel = 0x401b
    case d9Volume = 0x401c
    case d9Pan = 0x401d
    case d9DelaySend = 0x401e
    case d9IsMixOn = 0x401f
    case d9DistOn = 0x4020
    case d9PcfOn = 0x4021
    case d9CompOn = 0x4022
    case fxMasterVolume = 0x5000
    case fxMasterCompOn = 0x5001
    case fxPcfOn = 0x5002
    case fxPcfPattern = 0x5003
    case fxPcfIsBP = 0x5004
    case fxPcfFreq = 0x5005
    case fxPcfQ = 0x5006
    case fxPcfAmt = 0x5007
    case fxPcfDec = 0x5008
    case fxDelayOn = 0x5009
    case fxDelaySteps = 0x500a
    case fxDelayIsTriplet = 0x500b
    case fxDelayFeedback = 0x500c
    case fxDelayPan = 0x500d
    case fxDistOn = 0x500e
    case fxDistAmount = 0x500f
    case fxDistShape = 0x5010
    case fxCompOn = 0x5011
    case fxCompRatio = 0x5012
    case fxCompThres = 0x5013
    case tempo = 0x6000
    case shuffle = 0x6001
    // Explicit public addresses are persistent; compact index is an implementation detail.
    public var storageIndex: Int { Int(((rawValue >> 12) - 1) * 64 + (rawValue & 0xfff)) }
    public func validated(_ value: Float) -> Float? {
        guard value.isFinite else { return nil }
        switch self {
        case .tempo: return max(20, min(240, value))
        case .fxDelaySteps: return max(1, min(16, value.rounded()))
        case .fxPcfPattern: return max(0, min(54, value.rounded()))
        default: return max(0, min(1, value))
        }
    }
    public var defaultValue: Float {
        switch self {
        case .tempo: return 140
        case .s1IsMixOn, .s2IsMixOn, .d8IsMixOn, .d9IsMixOn: return 1
        case .s1Volume, .s2Volume, .d8Volume, .d9Volume: return 0.8
        case .fxMasterVolume: return 0.7
        case .fxDelaySteps: return 3
        case .s1Pan, .s2Pan, .d8Pan, .d9Pan, .fxDelayPan: return 0.5
        case .s1Tune, .s2Tune, .d9Bdtune, .d9SdTune, .d9LtTune, .d9MtTune, .d9HtTune, .d9CcTune, .d9RcTune: return 0.5
        case .d8BdLevel, .d8SdLevel, .d8LtLevel, .d8MtLevel, .d8HtLevel, .d8RsLevel, .d8CpLevel, .d8CbLevel, .d8CyLevel, .d8OhLevel, .d8ChLevel,
             .d9BdLevel, .d9SdLevel, .d9LtLevel, .d9MtLevel, .d9HtLevel, .d9RsLevel, .d9CpLevel, .d9HhLevel, .d9CcLevel, .d9RcLevel: return 0.75
        case .s1Cutoff, .s2Cutoff, .s1Decay, .s2Decay, .s1EnvMod, .s2EnvMod, .s1Accent, .s2Accent,
             .d8BdTone, .d8BdDecay, .d8SdTune, .d8SdSnappy, .d8LtTune, .d8MtTune, .d8HtTune, .d8CyTone, .d8CyDecay, .d8OhDecay,
             .d9BdAttack, .d9BdDecay, .d9SdTone, .d9SdSnappy, .d9LtDecay, .d9MtDecay, .d9HtDecay, .d9ChDecay, .d9OhDecay,
             .fxPcfFreq, .fxPcfQ, .fxPcfAmt, .fxPcfDec, .fxDistAmount, .fxDistShape, .fxCompRatio, .fxCompThres: return 0.5
        case .fxDelayFeedback: return 0.35
        default: return 0
        }
    }
    public var isDiscrete: Bool {
        switch self {
        case .s1Waveform, .s2Waveform, .s1IsMixOn, .s2IsMixOn, .s1DistOn, .s2DistOn, .s1PcfOn, .s2PcfOn, .s1CompOn, .s2CompOn,
             .d8LtIsConga, .d8MtIsConga, .d8HtIsConga, .d8RsIsClaves, .d8CpIsMaracas, .d8IsMixOn, .d9IsMixOn,
             .d8DistOn, .d9DistOn, .d8PcfOn, .d9PcfOn, .d8CompOn, .d9CompOn, .fxMasterCompOn, .fxPcfOn, .fxPcfPattern,
             .fxPcfIsBP, .fxDelayOn, .fxDelaySteps, .fxDelayIsTriplet, .fxDistOn, .fxCompOn: return true
        default: return false
        }
    }
}
