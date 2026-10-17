/// Audio-owner state: track defaults and loop-latched overrides use two fixed
/// value routes, so mutations never involve a copy-on-write collection.
struct PatternSynthRouting {
    private struct Route {
        var track: SynthEngineKind = .tb303
        var pattern: SynthEngineKind?
        var effective: SynthEngineKind { pattern ?? track }
        mutating func setTrack(_ kind: SynthEngineKind) -> Bool {
            let before = effective
            track = kind
            return effective != before
        }
        mutating func latch(_ kind: SynthEngineKind?) -> Bool {
            let before = effective
            pattern = kind
            return effective != before
        }
    }
    private var one = Route(), two = Route()

    mutating func setTrackEngine(unit: Int, kind: SynthEngineKind) -> Bool {
        unit == 0 ? one.setTrack(kind) : two.setTrack(kind)
    }
    mutating func latchPattern(unit: Int, override: SynthEngineKind?) -> Bool {
        unit == 0 ? one.latch(override) : two.latch(override)
    }
    func effectiveEngine(unit: Int) -> SynthEngineKind {
        unit == 0 ? one.effective : two.effective
    }
    func trackEngine(unit: Int) -> SynthEngineKind {
        unit == 0 ? one.track : two.track
    }
}
