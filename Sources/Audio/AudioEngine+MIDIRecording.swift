import Foundation
import RedbirdCore

struct MIDIRecordingPosition {
    let pattern: Int
    let step: Int
    let beat: Double
    let loopStart: Double
    let loopDuration: Double
    let generation: UInt64
}

extension AudioEngine {
    /// Read audio-owned completed-block timing, never the delayed UI playhead.
    func recordingPosition(unit: Int) -> MIDIRecordingPosition? {
        guard (0..<4).contains(unit), let t = synthScopeSource.telemetry,
              (clock.isPlaying && t.isPlaying || t.recordingLimitReached), t.hasTriggered else { return nil }
        return MIDIRecordingPosition(pattern: t.unitPositions[unit].pattern, step: t.unitPositions[unit].step,
            beat: unit == 0 ? t.synthBeatOne : unit == 1 ? t.synthBeatTwo : Double(t.unitPositions[unit].step) * 0.25,
            loopStart: unit == 0 ? t.synthLoopStartOne : unit == 1 ? t.synthLoopStartTwo : 0,
            loopDuration: unit == 0 ? t.synthLoopDurationOne : unit == 1 ? t.synthLoopDurationTwo : 0,
            generation: t.transportGeneration)
    }
    func currentRecordingBeat(unit: Int) -> Double { recordingPosition(unit: unit)?.beat ?? 0 }
}

/// MainActor-only authoring; render only receives the existing immutable snapshots.
/// Pattern notes end at the first loop boundary; song notes follow audio time.
@MainActor final class MIDIRecordingSession {
    private weak var engine: AudioEngine?
    private struct PendingNote {
        let unit: Int, channel: Int, pattern: Int
        let note: UInt8, velocity: UInt8
        let start: Double, duration: Double, loopStart: Double, beatScale: Double
        let generation: UInt64
        let snap: SynthSnap
        let isFree: Bool
        var lastBeat: Double
    }
    private var pending: [PendingNote] = []
    private struct FreeTake {
        let pattern: Int
        var lastBeat: Double
        var minimumLength: Double
        var automaticLength: Double?
    }
    private var freeTakes: [Int: FreeTake] = [:]
    init(engine: AudioEngine) { self.engine = engine }

    func begin() {
        guard let engine else { return }
        for unit in 0..<2 {
            let state = unit == 0 ? engine.synth1State : engine.synth2State
            guard state.currentPattern.mode == .free, freeTakes[unit] == nil else { continue }
            let position = engine.recordingPosition(unit: unit)
            guard position == nil || position?.pattern == state.activePatternIndex else { continue }
            freeTakes[unit] = FreeTake(pattern: state.activePatternIndex, lastBeat: position?.beat ?? 0, minimumLength: state.currentPattern.durationBeats, automaticLength: nil)
        }
    }

    private func updateFreeTimelines(finalizing: Bool = false) {
        guard let engine else { return }
        if engine.isRecording { begin() }
        for unit in Array(freeTakes.keys) {
            guard var take = freeTakes[unit] else { continue }
            let state = unit == 0 ? engine.synth1State : engine.synth2State
            guard state.patterns.indices.contains(take.pattern) else { freeTakes[unit] = nil; continue }
            if let position = engine.recordingPosition(unit: unit), position.pattern == take.pattern {
                take.lastBeat = max(take.lastBeat, position.beat)
            }
            guard take.lastBeat > 0 else { freeTakes[unit] = take; continue }
            var pattern = state.patterns[take.pattern]
            guard pattern.mode == .free else { freeTakes[unit] = take; continue }
            if let automatic = take.automaticLength, pattern.durationBeats != automatic {
                take.minimumLength = max(take.minimumLength, pattern.durationBeats)
            }
            let block = pattern.stepDurationBeats * 16
            let position = finalizing ? max(0, take.lastBeat - 1e-9) : take.lastBeat + FreeSynthRollInteraction.minimumDurationBeats
            let end = min(FreeSynthPatternEditing.maximumDurationBeats, max(take.minimumLength, ceil(position / block) * block))
            let shouldChange = finalizing ? end != pattern.durationBeats : end > pattern.durationBeats
            if shouldChange { take.automaticLength = end }
            freeTakes[unit] = take
            if shouldChange { pattern.freeLengthBeats = end; state.patterns[take.pattern] = pattern }
        }
    }

    func patternModesChanged(unit: Int, slots: [Int]) {
        guard let engine else { return }
        let state = unit == 0 ? engine.synth1State : engine.synth2State
        let changed = pending.filter { note in
            note.unit == unit && slots.contains(note.pattern) && state.patterns.indices.contains(note.pattern)
                && (state.patterns[note.pattern].mode == .free) != note.isFree
        }
        guard !changed.isEmpty else { return }
        pending.removeAll { note in changed.contains { $0.unit == note.unit && $0.channel == note.channel && $0.note == note.note && $0.pattern == note.pattern } }
        finish(changed)
        freeTakes[unit] = nil
    }

    private func failRecording(_ message: String) {
        guard let engine else { return }
        engine.recordingError = message
        engine.isRecording = false
        engine.stopPlayback()
    }

    func noteOn(unit: Int, channel: Int, note: UInt8, velocity: UInt8, instrument: Int? = nil) {
        synchronize()
        guard let engine, engine.isRecording, let position = engine.recordingPosition(unit: unit) else { return }
        if unit >= 2 {
            guard let instrument else { return }
            if unit == 2, position.pattern == engine.tr808State.activePatternIndex {
                engine.controller.withPatternLaunchBatch {
                    engine.tr808State.editGridStep(instrument: instrument, step: position.step, value: 1)
                    if velocity >= 110 { engine.tr808State.editGridStep(instrument: 0, step: position.step, value: 1) }
                }
            } else if unit == 3, position.pattern == engine.tr909State.activePatternIndex {
                engine.tr909State.editGridStep(instrument: instrument, step: position.step, value: velocity >= 105 ? 2 : 1)
            }
            return
        }
        let state = unit == 0 ? engine.synth1State : engine.synth2State
        // A queued editor selection has no matching playhead until it actually plays.
        guard position.pattern == state.activePatternIndex else { return }
        if state.editingEngineKind == .tb303 && state.currentPattern.mode == .pattern {
            state.editPianoStep(position.step, midiNote: max(24, min(60, Int(note))), rest: false, accent: velocity >= 100)
            return
        }
        guard engine.soundEngineBackend.supportsFreeSynthNotes else { return }
        noteOff(channel: channel, note: note) // Retrigger finalizes the previous key instance.
        let storedCount = FreeSynthPatternEditing.displayNotes(state.currentPattern).count
        let reservedCount = pending.filter { $0.unit == unit && $0.pattern == position.pattern }.count
        guard storedCount + reservedCount < FreeSynthPatternEditing.capacity else {
            failRecording("Das Notenlimit dieses Patterns wurde erreicht. Die Aufnahme wurde beendet.")
            return
        }
        let isFree = state.currentPattern.mode == .free
        let duration = isFree ? FreeSynthPatternEditing.maximumDurationBeats : state.currentPattern.durationBeats
        // Legacy triplets play quarter-beat steps. Materialization projects them to
        // sixth-beat steps, so capture onset AND length in the same destination grid.
        // Use audio-owned loop duration: the editor may already have materialized
        // after the first chord key-up while audio is still in the legacy loop.
        let beatScale = !isFree && position.loopDuration > 0 ? duration / position.loopDuration : 1
        let start = max(0, min(position.beat * beatScale, duration - FreeSynthRollInteraction.minimumDurationBeats))
        pending.append(PendingNote(unit: unit, channel: channel, pattern: position.pattern, note: note,
            velocity: velocity, start: start, duration: duration, loopStart: position.loopStart, beatScale: beatScale,
            generation: position.generation, snap: state.snap, isFree: isFree, lastBeat: start))
    }
    func noteOff(channel: Int, note: UInt8) {
        synchronize()
        let finished = pending.filter { $0.channel == channel && $0.note == note }
        pending.removeAll { $0.channel == channel && $0.note == note }
        finish(finished)
    }
    func finishAll() {
        updateFreeTimelines(finalizing: true)
        let finished = pending
        pending.removeAll(keepingCapacity: true)
        finish(finished)
        freeTakes.removeAll(keepingCapacity: true)
    }
    func synchronize() {
        guard let engine else { return }
        updateFreeTimelines()
        let positions = [engine.recordingPosition(unit: 0), engine.recordingPosition(unit: 1)]
        var finished: [PendingNote] = []
        pending = pending.filter { note in
            guard let position = positions[note.unit] else { return true }
            if position.generation != note.generation || position.pattern != note.pattern || (!note.isFree && position.loopStart > note.loopStart) {
                finished.append(note); return false
            }
            return true
        }
        for i in pending.indices {
            if let position = positions[pending[i].unit] { pending[i].lastBeat = position.beat * pending[i].beatScale }
        }
        finish(finished)
        if engine.isRecording, engine.synthScopeSource.telemetry?.recordingLimitReached == true {
            finishAll()
            engine.isRecording = false
            engine.clock.isPlaying = false
            engine.onLiveReset?()
        }
    }
    private func finish(_ notes: [PendingNote]) {
        guard let engine, !notes.isEmpty else { return }
        engine.controller.withPatternLaunchBatch {
            for note in notes {
                let state = note.unit == 0 ? engine.synth1State : engine.synth2State
                guard state.patterns.indices.contains(note.pattern) else { continue }
                let position = engine.recordingPosition(unit: note.unit)
                let wrapped = !note.isFree && (position.map { $0.pattern != note.pattern || $0.loopStart > note.loopStart } ?? false)
                let end = wrapped ? note.duration : (position?.generation == note.generation && position?.pattern == note.pattern ? position!.beat * note.beatScale : note.lastBeat)
                let duration = max(FreeSynthRollInteraction.minimumDurationBeats, min(note.duration, end) - note.start)
                if note.isFree {
                    var pattern = state.patterns[note.pattern]
                    let block = pattern.stepDurationBeats * 16
                    let required = min(FreeSynthPatternEditing.maximumDurationBeats, ceil((note.start + duration) / block) * block)
                    if required > pattern.durationBeats { pattern.freeLengthBeats = required; state.patterns[note.pattern] = pattern }
                }
                var pattern = state.patterns[note.pattern]
                let selectedMode = pattern.mode
                if note.isFree { pattern.mode = .free }
                let inserted = FreeSynthRollInteraction.insertNote(midiNote: note.note, startBeat: note.start, durationBeats: duration,
                    velocity: Float(note.velocity) / 127, isAccent: note.velocity >= 105, in: &pattern, snap: note.snap)
                pattern.mode = selectedMode
                if inserted != nil { state.patterns[note.pattern] = pattern }
                else { failRecording("Die Note konnte nicht gespeichert werden. Die Aufnahme wurde beendet.") }
            }
        }
    }
}
