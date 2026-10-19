import Foundation
import CoreGraphics
import RedbirdCore

public enum SynthSnap: String, CaseIterable, Equatable, Identifiable {
    case off
    case quarter
    case eighth
    case sixteenth
    case thirtySecond

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .off: return "Aus"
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
        case .quarter: return 1.0 * factor
        case .eighth: return 0.5 * factor
        case .sixteenth: return 0.25 * factor
        case .thirtySecond: return 0.125 * factor
        }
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
            if let step = snap.stepBeats(triplet: pattern.isTriplet), end > step {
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
