import RealtimeSupport
public struct UnitPlaybackPosition: Equatable {
    public let step: Int, pattern: Int
    public init(step: Int, pattern: Int) { self.step=step;self.pattern=pattern }
}
/// A coherent completed-block observation. Failed reads keep the previous UI value.
public struct EngineTelemetry {
    public let pcfPhase: Double
    public let songPositionBeat: Double
    public let songModeEnabled: Bool
    public let recordingSeconds: Double
    public let recordingLimitReached: Bool
    public let synthBeatOne: Double, synthBeatTwo: Double
    public let synthLoopDurationOne: Double, synthLoopDurationTwo: Double
    public let synthLoopStartOne: Double, synthLoopStartTwo: Double
    public let synthEngineOne: SynthEngineKind, synthEngineTwo: SynthEngineKind
    public let unitPositions: [UnitPlaybackPosition], previousUnitPositions: [UnitPlaybackPosition]
    public let lastTickSampleClock: UInt64, blockStartSampleClock: UInt64, blockHostTime: UInt64
    public let sampleRate: Double, previousWasPlaying: Bool, hasTriggered: Bool
    public let acceptedRevision: UInt64
    public let acceptedRackRevision: UInt64
    public let pcfRoutingMask: UInt64
    public let compressorRoutingMask: UInt64
    public let samplesPerStep: Double
    public let transportGeneration: UInt64
    public let sampleClock: UInt64
    public let step: Int
    public let isPlaying: Bool
    public let peakL: Float
    public let peakR: Float
    public let queueDepth: UInt64
    public let errorCount: UInt64
    internal init(_ t: RTTelemetry) {
        pcfPhase = t.pcfPhase
        songPositionBeat = t.songPositionBeat; songModeEnabled = t.songModeEnabled != 0
        recordingSeconds = t.recordingSeconds; recordingLimitReached = t.recordingLimitReached != 0
        synthBeatOne = t.synthBeatOne; synthBeatTwo = t.synthBeatTwo
        synthLoopDurationOne = t.synthLoopDurationOne; synthLoopDurationTwo = t.synthLoopDurationTwo
        synthLoopStartOne = t.synthLoopStartOne; synthLoopStartTwo = t.synthLoopStartTwo
        synthEngineOne = SynthEngineKind(rawValue: Int(t.synthEngineOne)) ?? .tb303
        synthEngineTwo = SynthEngineKind(rawValue: Int(t.synthEngineTwo)) ?? .tb303
        var raw=t
        unitPositions=(0..<4).map { UnitPlaybackPosition(step:Int(rt_unit_step(&raw,UInt32($0),false)),pattern:Int(rt_unit_pattern(&raw,UInt32($0),false))) }
        previousUnitPositions=(0..<4).map { UnitPlaybackPosition(step:Int(rt_unit_step(&raw,UInt32($0),true)),pattern:Int(rt_unit_pattern(&raw,UInt32($0),true))) }
        lastTickSampleClock=t.lastTickClock;blockStartSampleClock=t.blockStartClock;blockHostTime=t.blockHostTime
        sampleRate=t.sampleRate;previousWasPlaying=t.previousWasPlaying != 0;hasTriggered=t.hasTriggered != 0
        pcfRoutingMask = t.pcfMask; compressorRoutingMask = t.compMask
        acceptedRackRevision = t.rackRevision; samplesPerStep = t.samplesPerStep
        acceptedRevision = t.revision; transportGeneration = t.generation
        sampleClock = t.sampleClock; step = Int(t.step); isPlaying = t.playing != 0
        peakL = t.peakL; peakR = t.peakR; queueDepth = t.queueDepth; errorCount = t.errors
    }
}
