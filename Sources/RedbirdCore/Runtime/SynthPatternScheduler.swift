import RealtimeSupport

struct SynthScheduledEvent {
    enum Kind { case noteOff, loopEnd, noteOn }
    var beat: Double
    var kind: Kind
    var noteID: UInt32 = 0
    var note: UInt8 = 0
    var velocity: Float = 0
    var continuesAtEnd: Bool = false
    var accent: Bool = false
    var legatoFromID: UInt32? = nil
    var legatoFromPreviousLoop: Bool = false
}
private struct SynthScheduleCursor {
    var start: Double = 0, duration: Double = 0
    var on = 0, off = 0
    var ended = true
    var nextBeat: Double = .infinity
}
private struct SynthTokenBinding { var id: UInt32 = 0; var token: UInt64 = 0 }

/// Storage is allocated on the host, then exclusively mutated by the audio owner.
/// Pattern copies and all searches are bounded (two units, 128 notes per unit).
final class SynthPatternScheduler {
    private let patterns: UnsafeMutablePointer<RTSynthPattern>
    private let cursors: UnsafeMutablePointer<SynthScheduleCursor>
    private let bindings: UnsafeMutablePointer<SynthTokenBinding>
    private let previous: UnsafeMutablePointer<SynthTokenBinding>
    private var bindingExtent0 = 0, bindingExtent1 = 0
    private var previousExtent0 = 0, previousExtent1 = 0
    init() {
        patterns = .allocate(capacity: 2); patterns.initialize(repeating: rt_empty_synth_pattern(), count: 2)
        cursors = .allocate(capacity: 2); cursors.initialize(repeating: SynthScheduleCursor(), count: 2)
        bindings = .allocate(capacity: 256); bindings.initialize(repeating: SynthTokenBinding(), count: 256)
        previous = .allocate(capacity: 256); previous.initialize(repeating: SynthTokenBinding(), count: 256)
    }
    deinit {
        for i in 0..<2 { rt_notes_release(rt_synth_extended(patterns.advanced(by: i))) }
        patterns.deinitialize(count: 2); patterns.deallocate()
        rt_notes_collect()
        cursors.deinitialize(count: 2); cursors.deallocate()
        bindings.deinitialize(count: 256); bindings.deallocate()
        previous.deinitialize(count: 256); previous.deallocate()
    }
    @inline(__always) private func bindExt(_ unit: Int) -> Int { unit == 0 ? bindingExtent0 : bindingExtent1 }
    @inline(__always) private func setBindExt(_ unit: Int, _ v: Int) { if unit == 0 { bindingExtent0 = v } else { bindingExtent1 = v } }
    @inline(__always) private func prevExt(_ unit: Int) -> Int { unit == 0 ? previousExtent0 : previousExtent1 }
    @inline(__always) private func setPrevExt(_ unit: Int, _ v: Int) { if unit == 0 { previousExtent0 = v } else { previousExtent1 = v } }

    func clearTokens(unit: Int) {
        let base = unit * 128
        let bExt = bindExt(unit), pExt = prevExt(unit)
        for i in base..<(base + bExt) { bindings[i] = SynthTokenBinding() }
        for i in base..<(base + pExt) { previous[i] = SynthTokenBinding() }
        setBindExt(unit, 0); setPrevExt(unit, 0)
    }
    /// Release only sequencer ownership. Live MIDI tokens belong to the adapter.
    func releaseTokens(unit: Int, release: (UInt64) -> Void) {
        let base = unit * 128
        let limit = max(bindExt(unit), prevExt(unit))
        for i in base..<(base + limit) {
            if bindings[i].token != 0 { release(bindings[i].token) }
            if previous[i].token != 0 && previous[i].token != bindings[i].token { release(previous[i].token) }
            bindings[i] = SynthTokenBinding(); previous[i] = SynthTokenBinding()
        }
        setBindExt(unit, 0); setPrevExt(unit, 0)
        cursors[unit] = SynthScheduleCursor()
    }
    func reset() { for u in 0..<2 { cursors[u] = SynthScheduleCursor(); clearTokens(unit: u) } }
    func beginPattern(unit: Int, pattern: UnsafePointer<RTSynthPattern>, startBeat: Double, durationBeats: Double) {
        let base = unit * 128
        let bExt = bindExt(unit), pExt = prevExt(unit)
        for i in base..<(base + bExt) { previous[i] = bindings[i]; bindings[i] = SynthTokenBinding() }
        if pExt > bExt {
            for i in (base + bExt)..<(base + pExt) { previous[i] = SynthTokenBinding() }
        }
        setPrevExt(unit, bExt); setBindExt(unit, 0)
        rt_synth_copy_pattern(patterns.advanced(by: unit), pattern)
        cursors[unit] = SynthScheduleCursor(start: startBeat, duration: durationBeats, on: 0, off: 0, ended: false)
        updateNextBeat(unit: unit)
    }
    func replacePattern(unit: Int, pattern: UnsafePointer<RTSynthPattern>, startBeat: Double, durationBeats: Double, elapsed: Double, alreadyCopied: Bool = false, release: (UInt64) -> Void) {
        let base = unit * 128
        let bExt = bindExt(unit)
        for i in base..<(base + bExt) where bindings[i].id != 0 {
            var n = RTSynthNote()
            if !rt_synth_find_note(pattern, bindings[i].id, &n) || Double(n.startBeat) >= elapsed || Double(n.startBeat + n.durationBeats) <= elapsed {
                release(bindings[i].token); bindings[i] = SynthTokenBinding()
            }
        }
        if !alreadyCopied {
            rt_synth_copy_pattern(patterns.advanced(by: unit), pattern)
        }
        cursors[unit].start = startBeat; cursors[unit].duration = durationBeats; cursors[unit].ended = false
        let count = Int(rt_synth_note_count(pattern))
        var low = 0, high = count
        while low < high { let mid = (low + high) / 2; if Double(note(unit: unit, index: mid).startBeat) < elapsed { low = mid + 1 } else { high = mid } }
        cursors[unit].on = low
        low = 0; high = count
        while low < high { let mid = (low + high) / 2; let n = endNote(unit: unit, index: mid); if Double(n.startBeat + n.durationBeats) < elapsed { low = mid + 1 } else { high = mid } }
        cursors[unit].off = low
        updateNextBeat(unit: unit)
    }
    private func note(unit: Int, index: Int) -> RTSynthNote {
        rt_synth_note(patterns.advanced(by: unit), UInt32(index))
    }
    private func endNote(unit: Int, index: Int) -> RTSynthNote {
        let order = Int(rt_synth_end_index(patterns.advanced(by: unit), UInt32(index)))
        return note(unit: unit, index: order)
    }
    private func updateNextBeat(unit: Int) {
        let c = cursors[unit]
        if c.ended { cursors[unit].nextBeat = .infinity; return }
        let p = patterns.advanced(by: unit)
        let count = Int(rt_synth_note_count(p))
        var beat = c.start + c.duration
        if c.on < count {
            let onBeat = c.start + Double(rt_synth_note(p, UInt32(c.on)).startBeat)
            if onBeat < beat { beat = onBeat }
        }
        if c.off < count {
            let n = endNote(unit: unit, index: c.off)
            let offBeat = c.start + min(c.duration, Double(n.startBeat + n.durationBeats))
            if offBeat <= beat { beat = offBeat }
        }
        cursors[unit].nextBeat = beat
    }
    private func peek(unit: Int) -> SynthScheduledEvent? {
        let c = cursors[unit]
        guard !c.ended else { return nil }
        let count = Int(rt_synth_note_count(patterns.advanced(by: unit)))
        var event = SynthScheduledEvent(beat: c.start + c.duration, kind: .loopEnd)
        if c.on < count {
            let n = note(unit: unit, index: c.on)
            let beat = c.start + Double(n.startBeat)
            if beat < event.beat {
                event = SynthScheduledEvent(beat: beat, kind: .noteOn, noteID: n.noteID, note: n.note, velocity: n.velocity, accent: n.flags & 1 != 0, legatoFromID: n.legatoFromID == 0 ? nil : n.legatoFromID, legatoFromPreviousLoop: n.flags & 2 != 0)
            }
        }
        if c.off < count {
            let n = endNote(unit: unit, index: c.off)
            // Match the host's Float end-order arithmetic, then clamp rounding at the edge.
            let beat = c.start + min(c.duration, Double(n.startBeat + n.durationBeats))
            if beat <= event.beat { event = SynthScheduledEvent(beat: beat, kind: .noteOff, noteID: n.noteID, continuesAtEnd: n.flags & 4 != 0) }
        }
        return event
    }
    @inline(__always) func nextEventBeat(unit: Int) -> Double? {
        let c = cursors[unit]
        return c.ended ? nil : c.nextBeat
    }
    func popNextEvent(unit: Int) -> SynthScheduledEvent? {
        guard let event = peek(unit: unit) else { return nil }
        switch event.kind {
        case .noteOn: cursors[unit].on += 1
        case .noteOff: cursors[unit].off += 1
        case .loopEnd: cursors[unit].ended = true
        }
        updateNextBeat(unit: unit)
        return event
    }
    func bindToken(unit: Int, noteID: UInt32, token: UInt64) {
        let base = unit * 128
        let ext = bindExt(unit)
        for i in base..<(base + ext) where bindings[i].id == noteID {
            bindings[i] = SynthTokenBinding(id: noteID, token: token); return
        }
        for i in base..<(base + ext) where bindings[i].id == 0 {
            bindings[i] = SynthTokenBinding(id: noteID, token: token); return
        }
        if ext < 128 {
            bindings[base + ext] = SynthTokenBinding(id: noteID, token: token)
            setBindExt(unit, ext + 1)
            return
        }
        // At most five native voices sound; older tokens are already stolen.
        var oldest = base
        for i in base..<(base + 128) where bindings[i].token < bindings[oldest].token { oldest = i }
        bindings[oldest] = SynthTokenBinding(id: noteID, token: token)
    }
    func token(unit: Int, noteID: UInt32) -> UInt64? { lookup(bindings, count: bindExt(unit), unit: unit, id: noteID) }
    func takeToken(unit: Int, noteID: UInt32) -> UInt64? {
        let base = unit * 128
        let ext = bindExt(unit)
        for i in base..<(base + ext) where bindings[i].id == noteID {
            let token = bindings[i].token
            bindings[i] = SynthTokenBinding()
            return token == 0 ? nil : token
        }
        return nil
    }
    func previousToken(unit: Int, noteID: UInt32) -> UInt64? { lookup(previous, count: prevExt(unit), unit: unit, id: noteID) }
    private func lookup(_ source: UnsafePointer<SynthTokenBinding>, count: Int, unit: Int, id: UInt32) -> UInt64? {
        let base = unit * 128
        for i in base..<(base + count) where source[i].id == id { return source[i].token == 0 ? nil : source[i].token }
        return nil
    }
}
