import Foundation
import CoreGraphics
import RedbirdCore

public enum SynthSnap: String, CaseIterable, Equatable, Identifiable {
    case off
    case whole
    case half
    case quarter
    case eighth
    case sixteenth
    case thirtySecond

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .off: return "Aus"
        case .whole: return "1/1"
        case .half: return "1/2"
        case .quarter: return "1/4"
        case .eighth: return "1/8"
        case .sixteenth: return "1/16"
        case .thirtySecond: return "1/32"
        }
    }

    public func stepBeats(triplet: Bool) -> Double? {
        let factor = triplet ? (2.0 / 3.0) : 1.0
        switch self {
        case .off: return nil
        case .whole: return 4.0 * factor
        case .half: return 2.0 * factor
        case .quarter: return 1.0 * factor
        case .eighth: return 0.5 * factor
        case .sixteenth: return 0.25 * factor
        case .thirtySecond: return 0.125 * factor
        }
    }
}

/// Musical note lengths stay straight even when the positioning grid uses triplets.
enum FreeSynthNoteLength: String, CaseIterable, Identifiable {
    case thirtySecond = "1/32", sixteenth = "1/16", eighth = "1/8"
    case quarter = "1/4", half = "1/2", whole = "1/1"

    var id: String { rawValue }
    var durationBeats: Double {
        switch self {
        case .thirtySecond: return 0.125
        case .sixteenth: return 0.25
        case .eighth: return 0.5
        case .quarter: return 1
        case .half: return 2
        case .whole: return 4
        }
    }
}

/// Pointer intent is resolved before changing the pattern. Insertion
/// commits on release only; scrolling or a cancelled drag cannot turn into a click.
struct FreeSynthRollEditorState {
    enum Edit: Equatable {
        case insert(midiNote: UInt8, startBeat: Double, durationBeats: Double, velocity: Float)
        case move(id: UInt32, startBeat: Double, midiNote: UInt8, baseDurationBeats: Double)
        case resize(id: UInt32, durationBeats: Double)
        case delete(id: UInt32)
        case velocity(id: UInt32, value: Float)
    }

    private struct Gesture {
        let start: CGPoint
        let hit: FreeSynthRollInteraction.HitTarget
        let patternIndex: Int
        let adjustingVelocity: Bool
        var crossedThreshold = false
        var crossedHorizontalThreshold = false
    }

    var noteLength: FreeSynthNoteLength = .sixteenth { didSet { insertionDurationBeats = noteLength.durationBeats } }
    private(set) var insertionDurationBeats: Double = 0.25
    private(set) var insertionPreview: Edit?
    var selectedNoteID: UInt32?
    private(set) var insertionVelocityMIDI = 127
    private var gesture: Gesture?
    private var suppressedUntilRelease = false
    var isTracking: Bool { gesture != nil || suppressedUntilRelease }

    mutating func beginGesture(at point: CGPoint, hit: FreeSynthRollInteraction.HitTarget, patternIndex: Int, adjustingVelocity: Bool = false) {
        guard !isTracking else { return }
        switch hit {
        case .body(let note), .resize(let note):
            selectedNoteID = note.id
            remember(note)
        case .none: selectedNoteID = nil
        }
        gesture = Gesture(start: point, hit: hit, patternIndex: patternIndex, adjustingVelocity: adjustingVelocity)
    }

    mutating func updateGesture(at point: CGPoint, patternIndex: Int, columnWidth: CGFloat, noteHeight: CGFloat = 10, stepBeats: Double = 0.25) -> Edit? {
        guard var active = gesture, !suppressedUntilRelease else { return nil }
        guard active.patternIndex == patternIndex else { resetForPatternChange(); return nil }
        let dx = point.x - active.start.x
        let dy = point.y - active.start.y
        if hypot(dx, dy) >= 4 { active.crossedThreshold = true }
        if abs(dx) >= 4 { active.crossedHorizontalThreshold = true }
        gesture = active
        if case .none = active.hit {
            let duration = active.crossedHorizontalThreshold
                ? max(FreeSynthRollInteraction.minimumDurationBeats, Double(dx / max(1, columnWidth)) * stepBeats)
                : insertionDurationBeats
            insertionPreview = .insert(midiNote: FreeSynthRollInteraction.midiNote(atY: active.start.y, noteHeight: noteHeight), startBeat: FreeSynthRollInteraction.beat(atX: active.start.x, columnWidth: columnWidth, stepBeats: stepBeats), durationBeats: duration, velocity: Float(insertionVelocityMIDI) / 127)
        }
        guard active.crossedThreshold else { return nil }
        let deltaBeats = FreeSynthRollInteraction.beat(atX: dx, columnWidth: columnWidth, stepBeats: stepBeats)
        switch active.hit {
        case .body(let note):
            if active.adjustingVelocity {
                let value = max(1, min(127, Int((note.velocity * 127).rounded()) - Int(dy.rounded())))
                return .velocity(id: note.id, value: Float(value) / 127)
            }
            let midi = UInt8(clamping: Int(note.midiNote) - Int((dy / max(1, noteHeight)).rounded()))
            return .move(id: note.id, startBeat: max(0, note.startBeat + deltaBeats), midiNote: min(127, midi), baseDurationBeats: note.durationBeats)
        case .resize(let note):
            if active.adjustingVelocity {
                let value = max(1, min(127, Int((note.velocity * 127).rounded()) - Int(dy.rounded())))
                return .velocity(id: note.id, value: Float(value) / 127)
            }
            // Vertical pointer jitter alone must never quantize a note's duration.
            guard active.crossedHorizontalThreshold else { return nil }
            return .resize(id: note.id, durationBeats: max(FreeSynthRollInteraction.minimumDurationBeats, note.durationBeats + deltaBeats))
        case .none: return nil
        }
    }

    mutating func endGesture(at point: CGPoint, patternIndex: Int, columnWidth: CGFloat, noteHeight: CGFloat = 10, stepBeats: Double = 0.25, canInsert: Bool = true) -> Edit? {
        let finalDrag = updateGesture(at: point, patternIndex: patternIndex, columnWidth: columnWidth, noteHeight: noteHeight, stepBeats: stepBeats)
        defer { gesture = nil; suppressedUntilRelease = false; insertionPreview = nil }
        guard let active = gesture, !suppressedUntilRelease, active.patternIndex == patternIndex else { return nil }
        if case .none = active.hit {
            // Vertical-only drags are navigation, not accidental note insertion.
            guard canInsert, !active.crossedThreshold || active.crossedHorizontalThreshold else { return nil }
            return insertionPreview
        }
        return finalDrag
    }

    mutating func remember(_ note: SynthNoteEvent) {
        insertionDurationBeats = note.durationBeats
    }

    mutating func cancelGesture(untilRelease: Bool = true) {
        if gesture != nil || !untilRelease { suppressedUntilRelease = untilRelease }
        gesture = nil
        insertionPreview = nil
    }

    mutating func resetForPatternChange() {
        cancelGesture(untilRelease: false)
        selectedNoteID = nil
    }

    mutating func setVelocityMIDI(_ velocity: Int, selectedNote: SynthNoteEvent?) -> Edit? {
        let value = max(1, min(127, velocity))
        if let selectedNote { return .velocity(id: selectedNote.id, value: Float(value) / 127) }
        insertionVelocityMIDI = value
        return nil
    }
}

public enum FreeSynthRollInteraction {
    public static let minimumDurationBeats: Double = 1.0 / 960.0
    public static let minimumVisibleWidth: CGFloat = 8
    public static let resizeHandleWidth: CGFloat = 6

    public enum HitTarget: Equatable {
        case none
        case body(SynthNoteEvent)
        case resize(SynthNoteEvent)
    }

    public static func stepBeats(for pattern: TB303Pattern) -> Double {
        pattern.isTriplet ? (1.0 / 6.0) : 0.25
    }

    /// Half-open absolute step window; long timelines never need a full-width drawing surface.
    public static func visibleStepRange(offset: CGFloat, width: CGFloat, columnWidth: CGFloat, totalSteps: Int) -> Range<Int> {
        let column = max(1, columnWidth)
        let lower = max(0, min(totalSteps, Int(floor(max(0, offset) / column))))
        let upper = max(lower, min(totalSteps, Int(ceil((max(0, offset) + max(0, width)) / column))))
        return lower..<upper
    }

    public static func visibleNotes<S: Sequence>(_ notes: S, steps: Range<Int>, stepBeats: Double) -> [SynthNoteEvent] where S.Element == SynthNoteEvent {
        let start = Double(steps.lowerBound) * stepBeats
        let end = Double(steps.upperBound) * stepBeats
        return notes.filter { $0.startBeat < end && $0.startBeat + $0.durationBeats > start }
    }

    public static func quantizedBeat(_ beat: Double, snap: SynthSnap, triplet: Bool) -> Double {
        guard let step = snap.stepBeats(triplet: triplet), step > 0 else { return beat }
        return (beat / step).rounded() * step
    }

    public static func xPosition(forBeat beat: Double, columnWidth: CGFloat, stepBeats: Double = 0.25) -> CGFloat {
        CGFloat(beat / max(minimumDurationBeats, stepBeats)) * columnWidth
    }

    public static func beat(atX x: CGFloat, columnWidth: CGFloat, stepBeats: Double = 0.25) -> Double {
        Double(x / max(1, columnWidth)) * stepBeats
    }

    public static func midiNote(atY y: CGFloat, noteHeight: CGFloat = 10) -> UInt8 {
        let row = Int(floor(y / max(1, noteHeight)))
        return UInt8(clamping: max(0, min(127, 127 - row)))
    }

    public static func noteRect(for note: SynthNoteEvent, columnWidth: CGFloat, noteHeight: CGFloat = 10, stepBeats: Double = 0.25) -> CGRect {
        let x = xPosition(forBeat: note.startBeat, columnWidth: columnWidth, stepBeats: stepBeats)
        let width = max(minimumVisibleWidth, xPosition(forBeat: note.durationBeats, columnWidth: columnWidth, stepBeats: stepBeats))
        let y = CGFloat(127 - Int(note.midiNote)) * noteHeight
        return CGRect(x: x + 1, y: y + 1, width: max(minimumVisibleWidth, width - 2), height: max(2, noteHeight - 2))
    }

    public static func hitTest(point: CGPoint, notes: [SynthNoteEvent], columnWidth: CGFloat, noteHeight: CGFloat = 10, stepBeats: Double = 0.25) -> HitTarget {
        for note in notes.reversed() {
            let rect = noteRect(for: note, columnWidth: columnWidth, noteHeight: noteHeight, stepBeats: stepBeats)
            guard rect.insetBy(dx: -1, dy: -0.5).contains(point) else { continue }
            let handleWidth = min(resizeHandleWidth, max(3, rect.width * 0.4))
            if point.x >= rect.maxX - handleWidth {
                return .resize(note)
            }
            return .body(note)
        }
        return .none
    }

    public static func moved(_ note: SynthNoteEvent, startBeat: Double, midiNote: UInt8, in pattern: TB303Pattern, snap: SynthSnap) -> SynthNoteEvent {
        let end = max(minimumDurationBeats, pattern.durationBeats)
        let rawStart = startBeat.isFinite ? startBeat : note.startBeat
        var quantized = quantizedBeat(rawStart, snap: snap, triplet: pattern.isTriplet)
        if quantized < 0 { quantized = 0 }
        if quantized >= end {
            if let step = snap.stepBeats(triplet: pattern.isTriplet) {
                quantized = max(0, floor((end - 1e-9) / step) * step)
            } else {
                quantized = max(0, end - minimumDurationBeats)
            }
        }
        let duration = max(minimumDurationBeats, min(note.durationBeats, end - quantized))
        var updated = note
        updated.midiNote = min(127, midiNote)
        updated.startBeat = quantized
        updated.durationBeats = duration
        return updated
    }

    public static func resized(_ note: SynthNoteEvent, durationBeats: Double, in pattern: TB303Pattern, snap: SynthSnap) -> SynthNoteEvent {
        let end = max(minimumDurationBeats, pattern.durationBeats)
        let maxDuration = max(minimumDurationBeats, end - note.startBeat)
        var target = durationBeats.isFinite ? max(minimumDurationBeats, durationBeats) : note.durationBeats
        if let step = snap.stepBeats(triplet: pattern.isTriplet), step > 0 {
            target = max(step, quantizedBeat(target, snap: snap, triplet: pattern.isTriplet))
        }
        var updated = note
        updated.durationBeats = max(minimumDurationBeats, min(maxDuration, target))
        return updated
    }

    public static func nextNoteID(in notes: [SynthNoteEvent]) -> UInt32 {
        (notes.map(\.id).max() ?? 0) &+ 1
    }

    public static func isAtCapacity(_ pattern: TB303Pattern) -> Bool {
        (pattern.freeNotes?.count ?? 0) >= FreeSynthPatternEditing.capacity
    }

    public static func statusMessage(for pattern: TB303Pattern, editingEngine: SynthEngineKind, supportsFreeNotes: Bool) -> String? {
        if !supportsFreeNotes && (editingEngine != .tb303 || pattern.mode == .free) {
            return "Hinweis: Aktuelles Audio-Backend unterstützt keine freien Synth-Noten/Akkorde (nur C++ Direct). Notendaten bleiben erhalten."
        }
        if isAtCapacity(pattern) {
            return "Limit erreicht: Maximal \(FreeSynthPatternEditing.capacity) freie Noten pro Pattern."
        }
        return nil
    }

    @discardableResult
    public static func insertNote(
        midiNote: UInt8,
        startBeat: Double,
        durationBeats: Double? = nil,
        velocity: Float = 1.0,
        isAccent: Bool = false,
        in pattern: inout TB303Pattern,
        snap: SynthSnap = .off
    ) -> SynthNoteEvent? {
        guard midiNote <= 127, startBeat.isFinite, velocity.isFinite, velocity > 0 else { return nil }
        var working = FreeSynthPatternEditing.materialize(pattern)
        guard var notes = working.freeNotes, notes.count < FreeSynthPatternEditing.capacity else { return nil }
        let defaultDuration = stepBeats(for: working)
        let requestedDuration = durationBeats ?? defaultDuration
        guard requestedDuration.isFinite, requestedDuration > 0 else { return nil }
        let id = nextNoteID(in: notes)
        guard id != 0 else { return nil }
        let prototype = SynthNoteEvent(
            id: id,
            midiNote: midiNote,
            startBeat: max(0, startBeat),
            durationBeats: requestedDuration,
            velocity: min(1, velocity),
            isAccent: isAccent
        )
        let placed = moved(prototype, startBeat: startBeat, midiNote: midiNote, in: working, snap: snap)
        notes.append(placed)
        working.freeNotes = notes
        guard (try? FreeSynthPatternEditing.validate(working)) != nil else { return nil }
        pattern = working
        return placed
    }

    @discardableResult
    public static func moveNote(
        id: UInt32,
        startBeat: Double,
        midiNote: UInt8,
        in pattern: inout TB303Pattern,
        snap: SynthSnap = .off,
        baseDurationBeats: Double? = nil
    ) -> SynthNoteEvent? {
        guard id != 0, midiNote <= 127, startBeat.isFinite else { return nil }
        var working = FreeSynthPatternEditing.materialize(pattern)
        guard var notes = working.freeNotes, let index = notes.firstIndex(where: { $0.id == id }) else { return nil }
        var source = notes[index]
        if let baseDurationBeats, baseDurationBeats.isFinite, baseDurationBeats > 0 {
            source.durationBeats = baseDurationBeats
        }
        var updated = moved(source, startBeat: startBeat, midiNote: midiNote, in: working, snap: snap)
        if updated.startBeat != notes[index].startBeat || updated.durationBeats != notes[index].durationBeats {
            updated.legatoFromID = nil
            updated.legatoFromPreviousLoop = false
            for i in notes.indices where notes[i].legatoFromID == id {
                notes[i].legatoFromID = nil
                notes[i].legatoFromPreviousLoop = false
            }
        }
        notes[index] = updated
        working.freeNotes = notes
        cleanupBrokenLegatoLinks(in: &working)
        guard (try? FreeSynthPatternEditing.validate(working)) != nil,
              let finalNote = working.freeNotes?.first(where: { $0.id == id }) else { return nil }
        pattern = working
        return finalNote
    }

    @discardableResult
    public static func resizeNote(
        id: UInt32,
        durationBeats: Double,
        in pattern: inout TB303Pattern,
        snap: SynthSnap = .off
    ) -> SynthNoteEvent? {
        guard id != 0, durationBeats.isFinite, durationBeats > 0 else { return nil }
        var working = FreeSynthPatternEditing.materialize(pattern)
        guard var notes = working.freeNotes, let index = notes.firstIndex(where: { $0.id == id }) else { return nil }
        let updated = resized(notes[index], durationBeats: durationBeats, in: working, snap: snap)
        notes[index] = updated
        working.freeNotes = notes
        cleanupBrokenLegatoLinks(in: &working)
        guard (try? FreeSynthPatternEditing.validate(working)) != nil,
              let finalNote = working.freeNotes?.first(where: { $0.id == id }) else { return nil }
        pattern = working
        return finalNote
    }

    @discardableResult
    public static func setVelocity(id: UInt32, velocity: Float, in pattern: inout TB303Pattern) -> Bool {
        guard id != 0, velocity.isFinite else { return false }
        var working = FreeSynthPatternEditing.materialize(pattern)
        guard var notes = working.freeNotes, let index = notes.firstIndex(where: { $0.id == id }) else { return false }
        notes[index].velocity = max(1.0 / 127, min(1, velocity))
        working.freeNotes = notes
        guard (try? FreeSynthPatternEditing.validate(working)) != nil else { return false }
        pattern = working
        return true
    }

    @discardableResult
    public static func deleteNote(id: UInt32, in pattern: inout TB303Pattern) -> Bool {
        guard id != 0 else { return false }
        var working = FreeSynthPatternEditing.materialize(pattern)
        guard var notes = working.freeNotes, let index = notes.firstIndex(where: { $0.id == id }) else { return false }
        notes.remove(at: index)
        for i in notes.indices where notes[i].legatoFromID == id {
            notes[i].legatoFromID = nil
            notes[i].legatoFromPreviousLoop = false
        }
        working.freeNotes = notes
        cleanupBrokenLegatoLinks(in: &working)
        guard (try? FreeSynthPatternEditing.validate(working)) != nil else { return false }
        pattern = working
        return true
    }

    @discardableResult
    public static func toggleAccent(id: UInt32, in pattern: inout TB303Pattern) -> Bool {
        guard id != 0 else { return false }
        var working = FreeSynthPatternEditing.materialize(pattern)
        guard var notes = working.freeNotes, let index = notes.firstIndex(where: { $0.id == id }) else { return false }
        notes[index].isAccent.toggle()
        working.freeNotes = notes
        guard (try? FreeSynthPatternEditing.validate(working)) != nil else { return false }
        pattern = working
        return true
    }

    @discardableResult
    public static func toggleSlide(id: UInt32, in pattern: inout TB303Pattern) -> Bool {
        guard id != 0 else { return false }
        var working = FreeSynthPatternEditing.materialize(pattern)
        guard var notes = working.freeNotes, let index = notes.firstIndex(where: { $0.id == id }) else { return false }
        let currentNote = notes[index]
        if currentNote.isSlide {
            notes[index].legatoFromID = nil
            notes[index].legatoFromPreviousLoop = false
        } else {
            let predecessors = notes.filter { $0.id != id && $0.startBeat < currentNote.startBeat + 1e-6 }
                .sorted { ($0.startBeat + $0.durationBeats) > ($1.startBeat + $1.durationBeats) }
            if let pred = predecessors.first {
                if pred.startBeat + pred.durationBeats < currentNote.startBeat - 1e-6 {
                    if let predIdx = notes.firstIndex(where: { $0.id == pred.id }) {
                        notes[predIdx].durationBeats = currentNote.startBeat - pred.startBeat
                    }
                }
                notes[index].legatoFromID = pred.id
                notes[index].legatoFromPreviousLoop = false
            } else if currentNote.startBeat <= 0.05 {
                let loopEnd = working.durationBeats
                if let lastNote = notes.filter({ $0.id != id }).sorted(by: { ($0.startBeat + $0.durationBeats) > ($1.startBeat + $1.durationBeats) }).first {
                    if let lastIdx = notes.firstIndex(where: { $0.id == lastNote.id }) {
                        notes[lastIdx].durationBeats = max(0.05, loopEnd - lastNote.startBeat)
                    }
                    notes[index].startBeat = 0
                    notes[index].legatoFromID = lastNote.id
                    notes[index].legatoFromPreviousLoop = true
                }
            }
        }
        working.freeNotes = notes
        cleanupBrokenLegatoLinks(in: &working)
        guard (try? FreeSynthPatternEditing.validate(working)) != nil else { return false }
        pattern = working
        return true
    }

    public static func cleanupBrokenLegatoLinks(in pattern: inout TB303Pattern) {
        guard var notes = pattern.freeNotes else { return }
        let end = pattern.durationBeats
        let byID = Dictionary(notes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for i in notes.indices {
            guard let fromID = notes[i].legatoFromID else {
                notes[i].legatoFromPreviousLoop = false
                continue
            }
            guard let pred = byID[fromID] else {
                notes[i].legatoFromID = nil
                notes[i].legatoFromPreviousLoop = false
                continue
            }
            if notes[i].legatoFromPreviousLoop {
                let startsAtZero = abs(notes[i].startBeat) <= 1e-9
                let reachesLoopEnd = abs((pred.startBeat + pred.durationBeats) - end) <= 1e-9
                if !startsAtZero || !reachesLoopEnd {
                    notes[i].legatoFromID = nil
                    notes[i].legatoFromPreviousLoop = false
                } else {
                    notes[i].startBeat = 0
                }
            } else {
                let validOrder = pred.id != notes[i].id &&
                    pred.startBeat <= notes[i].startBeat + 1e-9 &&
                    pred.startBeat + pred.durationBeats >= notes[i].startBeat - 1e-9
                if !validOrder {
                    notes[i].legatoFromID = nil
                    notes[i].legatoFromPreviousLoop = false
                }
            }
        }
        let updatedByID = Dictionary(notes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for i in notes.indices {
            var visited: Set<UInt32> = [notes[i].id]
            var current = notes[i]
            while let fromID = current.legatoFromID, !current.legatoFromPreviousLoop {
                guard let pred = updatedByID[fromID], visited.insert(fromID).inserted else {
                    notes[i].legatoFromID = nil
                    notes[i].legatoFromPreviousLoop = false
                    break
                }
                current = pred
            }
        }
        pattern.freeNotes = notes
    }
}

/// Start-sorted interval index built on the UI thread once after pattern edits.
/// Prefix end bounds also find notes that begin before the viewport but sustain into it.
public struct FreeSynthRollNoteIndex {
    private let notes: [SynthNoteEvent]
    private let maximumEnds: [Double]

    public init(notes: [SynthNoteEvent]) {
        self.notes = notes.sorted { $0.startBeat < $1.startBeat }
        var maximum: Double = 0
        self.maximumEnds = self.notes.map { note in
            maximum = max(maximum, note.startBeat + note.durationBeats)
            return maximum
        }
    }

    public func notes(in steps: Range<Int>, stepBeats: Double) -> [SynthNoteEvent] {
        let start = Double(steps.lowerBound) * stepBeats
        let end = Double(steps.upperBound) * stepBeats
        var lower = 0, upper = notes.count
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if maximumEnds[middle] <= start { lower = middle + 1 } else { upper = middle }
        }
        var index = lower
        while index < notes.count, notes[index].startBeat < end { index += 1 }
        return FreeSynthRollInteraction.visibleNotes(notes[lower..<index], steps: steps, stepBeats: stepBeats)
    }
}
