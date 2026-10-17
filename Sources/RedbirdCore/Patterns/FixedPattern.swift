import RealtimeSupport
/// Fixed-layout, reference-free render data. UI conversion happens before publication.
public struct FixedPattern {
    public var storage = rt_empty_pattern()
    public var engineOverride: SynthEngineKind? {
        get { withUnsafePointer(to: storage) { SynthEngineKind(rawValue: Int(rt_pattern_engine($0))) } }
        set { rt_set_pattern_engine(&storage, Int32(newValue?.rawValue ?? -1)) }
    }
    public init(length: Int = 16, triplet: Bool = false, revision: UInt64 = 0) {
        storage.length = UInt32(max(1, min(64, length)))
        storage.triplet = triplet ? 1 : 0; storage.revision = revision
        for i in 0..<64 { rt_set_step(&storage, UInt32(i), 36, 4) }
    }
    public mutating func setSynthLength(_ pattern: TB303Pattern) {
        storage.freeMode = pattern.mode == .free ? 1 : 0
        storage.durationBeats = pattern.mode == .free ? pattern.durationBeats : 0
    }
    public mutating func setStep(_ step: Int, midiNote: Int, accent: Bool, slide: Bool, rest: Bool, gate: Float = 0.6) {
        guard (0..<64).contains(step) else { return }
        rt_set_step(&storage, UInt32(step), Int16(clamping: max(0, min(127, midiNote))), (accent ? 1 : 0) | (slide ? 2 : 0) | (rest ? 4 : 0))
        let bounded = gate.isFinite ? max(0.05,min(1,gate)) : 0.6
        rt_set_gate(&storage,UInt32(step),bounded == 0.6 ? 0 : UInt8((bounded*127).rounded()))
    }
    public mutating func setHit(instrument: Int, step: Int, value: UInt8) {
        guard (0..<12).contains(instrument), (0..<64).contains(step) else { return }
        rt_set_hit(&storage, UInt32(instrument), UInt32(step), min(3, value))
    }
}
