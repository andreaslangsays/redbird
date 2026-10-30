public enum FreeSynthPatternEditing {
    public static let capacity = 131_072
    public static let maximumDurationBeats: Double = 3600

    /// Pure legacy projection. Original steps and engine binding remain untouched.
    public static func displayNotes(_ pattern: TB303Pattern) -> [SynthNoteEvent] {
        if let notes = pattern.freeNotes { return notes }
        let beat = pattern.isTriplet ? 1.0 / 6 : 1.0 / 4
        let count = max(0, min(TB303Pattern.stepCapacity, min(pattern.stepCount, pattern.steps.count)))
        return (0..<count).compactMap { index in
            let step = pattern.steps[index]
            guard !step.isRest else { return nil }
            // Legacy tick processing precedes gate countdown at a step boundary.
            // Canonical beat projection therefore retains encoded full gates as
            // held, as well as slide gates; rests still interrupt modern legato.
            let previous = pattern.steps[index == 0 ? count - 1 : index - 1]
            let held = !previous.isRest && (previous.isSlide || legacyGateFraction(previous.gateFraction) == 1)
            let connected = step.isSlide && held
            let wraps = index == 0 && connected
            let gateFraction = legacyGateFraction(step.gateFraction)
            let start = Double(index) * beat
            let next = index + 1 == count ? pattern.normalDurationBeats : Double(index + 1) * beat
            return SynthNoteEvent(id: UInt32(index + 1), midiNote: UInt8(clamping: step.midiNoteNumber),
                                  startBeat: start,
                                  durationBeats: (next - start) * (step.isSlide ? 1 : gateFraction),
                                  isAccent: step.isAccent, legatoFromID: connected ? UInt32(index == 0 ? count : index) : nil,
                                  legatoFromPreviousLoop: wraps)
        }
    }

    /// Match the existing fixed step payload's 0 sentinel and 127-level gates.
    /// Authored free notes never use this conversion. At fractional sample step
    /// lengths the legacy countdown can differ by one sample; unedited patterns
    /// continue to use that legacy path rather than this canonical projection.
    private static func legacyGateFraction(_ value: Float) -> Double {
        let gate = value.isFinite ? max(0.05, min(1, value)) : 0.6
        let encodedGate = gate == 0.6 ? 0 : Int((gate * 127).rounded())
        return encodedGate == 0 ? 0.6 : Double(encodedGate) / 127
    }

    public static func materialize(_ pattern: TB303Pattern) -> TB303Pattern {
        guard pattern.freeNotes == nil else { return pattern }
        var result = pattern; result.freeNotes = displayNotes(pattern); return result
    }

    /// Playback projection only: stored notes and their original durations stay intact.
    public static func audibleNotes(_ pattern: TB303Pattern) -> [SynthNoteEvent] {
        let end = pattern.durationBeats
        let original = displayNotes(pattern)
        let originalEnds = Dictionary(original.map { ($0.id, $0.startBeat + $0.durationBeats) }, uniquingKeysWith: { first, _ in first })
        var notes = original.compactMap { note -> SynthNoteEvent? in
            guard note.startBeat < end else { return nil }
            var result = note
            result.durationBeats = min(note.durationBeats, end - note.startBeat)
            return result
        }
        let byID = Dictionary(notes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for index in notes.indices {
            guard let id = notes[index].legatoFromID else { continue }
            guard let previous = byID[id],
                  !notes[index].legatoFromPreviousLoop || (previous.startBeat + previous.durationBeats == end && originalEnds[id] == end) else {
                notes[index].legatoFromID = nil
                notes[index].legatoFromPreviousLoop = false
                continue
            }
            // A clipped predecessor no longer reaches an arriving legato note.
            if !notes[index].legatoFromPreviousLoop && previous.startBeat + previous.durationBeats < notes[index].startBeat {
                notes[index].legatoFromID = nil
            }
        }
        return notes
    }

    public static func validate(_ pattern: TB303Pattern) throws {
        guard (1...TB303Pattern.stepCapacity).contains(pattern.stepCount), pattern.steps.count == TB303Pattern.stepCapacity,
              pattern.steps.enumerated().allSatisfy({ index, step in
                  step.stepIndex == index && (0...12).contains(step.note) && step.gateFraction.isFinite && (0.05...1).contains(step.gateFraction)
              }) else { throw RackDocumentError.invalid("Ungültiges 303-Pattern.") }
        for duration in [pattern.freeLengthBeats, pattern.retainedDurationBeats].compactMap({ $0 }) {
            guard duration.isFinite, duration > 0, duration <= maximumDurationBeats else {
                throw RackDocumentError.invalid("Ungültige Free-Patternlänge.")
            }
        }
        if let source = pattern.shiftSource {
            var original = pattern
            original.freeNotes = source.notes
            guard source.durationBeats == pattern.durationBeats,
                  let projected = SynthPatternShift.project(source), projected == pattern.freeNotes else {
                throw RackDocumentError.invalid("Ungültige Pattern-Verschiebungsreferenz.")
            }
            try validate(original)
        }
        guard let notes = pattern.freeNotes else { return }
        guard notes.count <= capacity else { throw RackDocumentError.invalid("Höchstens \(capacity) freie Noten pro Pattern.") }
        let contentEnd = pattern.storedDurationBeats
        var byID: [UInt32: SynthNoteEvent] = [:]
        for note in notes {
            guard note.id != 0, byID[note.id] == nil, note.midiNote <= 127,
                  note.startBeat.isFinite, note.startBeat >= 0, note.startBeat < contentEnd,
                  note.durationBeats.isFinite, note.durationBeats > 0,
                  note.startBeat + note.durationBeats <= contentEnd,
                  note.velocity.isFinite, note.velocity > 0, note.velocity <= 1 else {
                throw RackDocumentError.invalid("Ungültige freie Note oder doppelte Noten-ID.")
            }
            byID[note.id] = note
        }
        for note in notes {
            if note.legatoFromPreviousLoop {
                guard note.startBeat == 0, let id = note.legatoFromID, let previous = byID[id],
                      (previous.startBeat + previous.durationBeats == pattern.durationBeats ||
                       previous.startBeat + previous.durationBeats == pattern.freeLengthBeats ||
                       (pattern.retainedDurationBeats != nil && previous.startBeat + previous.durationBeats <= contentEnd)) else {
                    throw RackDocumentError.invalid("Ungültige Legato-Verbindung zur vorigen Wiederholung.")
                }
            }
        }
        // Three-color walk visits each edge once, including a long legato chain.
        // Previous-loop links advance iteration and intentionally end this walk.
        var completed: Set<UInt32> = []
        for note in notes where !completed.contains(note.id) {
            var path: Set<UInt32> = []
            var current = note
            while true {
                if completed.contains(current.id) { break }
                guard path.insert(current.id).inserted else { throw RackDocumentError.invalid("Zyklische Legato-Verbindung.") }
                guard let id = current.legatoFromID else { break }
                guard let previous = byID[id] else { throw RackDocumentError.invalid("Ungültige Legato-Verbindung.") }
                if current.legatoFromPreviousLoop { break }
                current = previous
            }
            completed.formUnion(path)
        }
    }
}
