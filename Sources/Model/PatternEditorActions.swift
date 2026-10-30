import RedbirdCore

extension TB303State {
    /// The pattern binding wins; the track default supplies an unbound pattern's editor engine.
    var editingEngineKind: SynthEngineKind { currentPattern.engineOverride ?? engineKind }

    func randomizeCurrentPattern() {
        PatternOperations.randomizeTB303(pattern: &currentPattern, engine: engineKind)
    }

    func editPianoStep(_ index: Int, midiNote: Int? = nil, gate: Float? = nil, rest: Bool? = nil, accent: Bool? = nil, slide: Bool? = nil) {
        guard (0..<currentPattern.stepCount).contains(index), midiNote == nil || (24...60).contains(midiNote!), gate == nil || (gate!.isFinite && (0.05...1).contains(gate!)) else { return }
        var p=currentPattern; var s=p.steps[index]
        if let midiNote {
            let octave = midiNote < 36 ? -1 : midiNote >= 48 ? 1 : 0
            s.note=midiNote-36-octave*12;s.octave=octave;s.isRest=false
        }
        if let gate { s.gateFraction=gate };if let rest { s.isRest=rest };if let accent { s.isAccent=accent };if let slide { s.isSlide=slide }
        guard s != p.steps[index] else { return }
        p.steps[index]=s
        if var notes = p.freeNotes {
            let beat = p.stepDurationBeats
            let start = Double(index) * beat
            let end = start + beat
            for i in notes.indices where notes[i].startBeat >= start - 1e-4 && notes[i].startBeat < end - 1e-4 {
                if let accent { notes[i].isAccent = accent }
                if let slide {
                    if slide {
                        let prevStart = start - beat
                        if let pred = notes.first(where: { $0.startBeat >= prevStart - 1e-4 && $0.startBeat < start - 1e-4 }) {
                            notes[i].legatoFromID = pred.id
                        }
                    } else {
                        notes[i].legatoFromID = nil
                        notes[i].legatoFromPreviousLoop = false
                    }
                }
            }
            p.freeNotes = notes
        }
        currentPattern=p
    }

    @discardableResult
    func insertFreeNote(midiNote: UInt8, startBeat: Double, durationBeats: Double? = nil, velocity: Float = 1.0, isAccent: Bool = false, patternIndex: Int? = nil, snapOverride: SynthSnap? = nil) -> SynthNoteEvent? {
        let index = patternIndex ?? activePatternIndex
        guard patterns.indices.contains(index) else { return nil }
        var p = patterns[index]
        guard let inserted = FreeSynthRollInteraction.insertNote(midiNote: midiNote, startBeat: startBeat, durationBeats: durationBeats, velocity: velocity, isAccent: isAccent, in: &p, snap: snapOverride ?? snap) else { return nil }
        patterns[index] = p
        return inserted
    }

    @discardableResult
    func moveFreeNote(id: UInt32, startBeat: Double, midiNote: UInt8, baseDurationBeats: Double? = nil) -> SynthNoteEvent? {
        var p = currentPattern
        guard let moved = FreeSynthRollInteraction.moveNote(id: id, startBeat: startBeat, midiNote: midiNote, in: &p, snap: snap, baseDurationBeats: baseDurationBeats) else { return nil }
        currentPattern = p
        return moved
    }

    @discardableResult
    func resizeFreeNote(id: UInt32, durationBeats: Double) -> SynthNoteEvent? {
        var p = currentPattern
        guard let resized = FreeSynthRollInteraction.resizeNote(id: id, durationBeats: durationBeats, in: &p, snap: snap) else { return nil }
        currentPattern = p
        return resized
    }

    @discardableResult
    func setFreeNoteVelocity(id: UInt32, velocity: Float) -> Bool {
        var p = currentPattern
        guard FreeSynthRollInteraction.setVelocity(id: id, velocity: velocity, in: &p) else { return false }
        currentPattern = p
        return true
    }

    @discardableResult
    func deleteFreeNote(id: UInt32) -> Bool {
        var p = currentPattern
        guard FreeSynthRollInteraction.deleteNote(id: id, in: &p) else { return false }
        currentPattern = p
        return true
    }

    @discardableResult
    func toggleFreeNoteAccent(id: UInt32) -> Bool {
        var p = currentPattern
        guard FreeSynthRollInteraction.toggleAccent(id: id, in: &p) else { return false }
        currentPattern = p
        return true
    }

    @discardableResult
    func toggleFreeNoteSlide(id: UInt32) -> Bool {
        var p = currentPattern
        guard FreeSynthRollInteraction.toggleSlide(id: id, in: &p) else { return false }
        currentPattern = p
        return true
    }
}
extension TR808State {
    func editGridStep(instrument: Int,step: Int,value: UInt8) {
        guard (0..<12).contains(instrument),(0..<currentPattern.stepCount).contains(step),value<=1 else {return}
        var p=currentPattern;guard p.steps[instrument][step] != (value>0) else{return};p.steps[instrument][step]=value>0;currentPattern=p
    }
}
extension TR909State {
    func editGridStep(instrument: Int,step: Int,value: UInt8) {
        guard (0..<12).contains(instrument),(0..<currentPattern.stepCount).contains(step),value<=3 else{return}
        var p=currentPattern;guard p.steps[instrument][step] != value else{return};p.steps[instrument][step]=value;currentPattern=p
    }
}

extension TB303State {
    public var displayedStepCount: Int {
        currentPattern.mode == .free
            ? max(1, Int((currentPattern.durationBeats / FreeSynthRollInteraction.stepBeats(for: currentPattern)).rounded(.up)))
            : currentPattern.stepCount
    }

    public func maximumFreeSteps(bpm: Double) -> Int {
        let tempo = bpm.isFinite ? max(20, min(240, bpm)) : 120
        return max(1, Int((900 * tempo / 60 / FreeSynthRollInteraction.stepBeats(for: currentPattern)).rounded(.down)))
    }

    public func setPatternMode(_ mode: SynthPatternMode) {
        var pattern = currentPattern
        guard pattern.mode != mode else { return }
        if mode == .free, pattern.freeLengthBeats == nil {
            pattern.freeLengthBeats = pattern.durationBeats
        }
        pattern.mode = mode
        currentPattern = pattern
        editStepIndex = min(editStepIndex, pattern.stepCount - 1)
    }

    public func resizeCurrentPattern(steps: Int, bpm: Double) {
        var pattern = currentPattern
        if pattern.mode == .free {
            pattern.freeLengthBeats = Double(max(1, min(maximumFreeSteps(bpm: bpm), steps))) * FreeSynthRollInteraction.stepBeats(for: pattern)
        } else {
            pattern.stepCount = max(1, min(64, steps))
        }
        currentPattern = pattern
        editStepIndex = max(0, min(editStepIndex, pattern.stepCount - 1))
    }
}
extension TR808State {
    public func resizeCurrentPattern(steps: Int) {
        var pattern = currentPattern
        pattern.stepCount = max(1, min(64, steps))
        currentPattern = pattern
    }
}
extension TR909State {
    public func resizeCurrentPattern(steps: Int) {
        var pattern = currentPattern
        pattern.stepCount = max(1, min(64, steps))
        currentPattern = pattern
    }
}

extension TB303State {
    @discardableResult
    func shiftCurrentPattern(steps: Int) -> Bool {
        var pattern = currentPattern
        guard PatternOperations.shiftTB303(pattern: &pattern, steps: steps) else { return false }
        if pattern != currentPattern { currentPattern = pattern }
        return true
    }
}
extension TR808State {
    @discardableResult
    func shiftCurrentPattern(steps: Int) -> Bool {
        var pattern = currentPattern
        PatternOperations.shiftTR808(pattern: &pattern, steps: steps)
        if pattern != currentPattern { currentPattern = pattern }
        return true
    }
}
extension TR909State {
    @discardableResult
    func shiftCurrentPattern(steps: Int) -> Bool {
        var pattern = currentPattern
        PatternOperations.shiftTR909(pattern: &pattern, steps: steps)
        if pattern != currentPattern { currentPattern = pattern }
        return true
    }
}
