import Foundation

/// Authoring provenance only. Playback uses the ordinary linear `freeNotes`.
/// Any note/geometry edit drops this reference; repeated rotations retain the
/// original identities and never accumulate extra seam fragments.
public struct SynthPatternShiftSource: Codable, Equatable {
    public var notes: [SynthNoteEvent]
    public var durationBeats: Double
    public var offsetBeats: Double
}

public enum SynthPatternShift {
    static func phase(_ value: Double, length: Double) -> Double {
        let result = value.truncatingRemainder(dividingBy: length)
        let positive = result < 0 ? result + length : result
        return positive < length.ulp * 4 || length - positive < length.ulp * 4 ? 0 : positive
    }

    /// nil means capacity/validation failure: callers must leave the pattern intact.
    static func shifted(_ pattern: TB303Pattern, steps: Int) -> TB303Pattern? {
        let prepared = pattern.mode == .free ? FreeSynthPatternEditing.materialize(pattern) : pattern
        guard let current = prepared.freeNotes else { return pattern }
        let length = prepared.durationBeats
        let source = prepared.shiftSource ?? SynthPatternShiftSource(notes: current, durationBeats: length, offsetBeats: 0)
        let offset = phase(source.offsetBeats + Double(steps) * pattern.stepDurationBeats, length: length)
        var result = prepared
        if offset == 0 {
            result.freeNotes = source.notes
        } else {
            let next = SynthPatternShiftSource(notes: source.notes, durationBeats: length, offsetBeats: offset)
            guard let projected = project(next) else { return nil }
            result.freeNotes = projected
            result.shiftSource = next
        }
        return result
    }

    /// Host-only, bounded by the same document/storage capacity as ordinary notes.
    static func project(_ source: SynthPatternShiftSource) -> [SynthNoteEvent]? {
        let length = source.durationBeats, offset = source.offsetBeats
        guard length.isFinite, length > 0, length <= FreeSynthPatternEditing.maximumDurationBeats,
              offset.isFinite, offset > 0, offset < length,
              source.notes.count <= FreeSynthPatternEditing.capacity else { return nil }
        var used = Set(source.notes.map(\.id))
        var candidate: UInt32 = 1
        func newID() -> UInt32? {
            while used.contains(candidate) {
                guard candidate < UInt32.max else { return nil }
                candidate += 1
            }
            used.insert(candidate)
            return candidate
        }
        var result: [SynthNoteEvent] = []
        var segments: [UInt32: [Int]] = [:]
        for original in source.notes {
            guard original.startBeat < length else { result.append(original); continue }
            // Reserve the same continuation identity for each source note even
            // when this particular phase needs no seam fragment. Otherwise a
            // live refresh could reuse a sounding tail ID for a different pitch.
            guard let continuationID = newID() else { return nil }
            let audibleDuration = min(original.durationBeats, length - original.startBeat)
            let start = phase(original.startBeat + offset, length: length)
            var head = original
            head.startBeat = start
            head.durationBeats = min(audibleDuration, length - start)
            // Subtraction followed by addition can overshoot by one ULP at
            // ordinary triplet boundaries. Keep strict document bounds intact.
            while start + head.durationBeats > length { head.durationBeats = head.durationBeats.nextDown }
            head.legatoFromID = nil; head.legatoFromPreviousLoop = false
            segments[original.id] = [result.count]
            result.append(head)
            let tailDuration = audibleDuration - head.durationBeats
            if tailDuration > length.ulp * 4 {
                var tail = original
                tail.id = continuationID; tail.startBeat = 0; tail.durationBeats = tailDuration
                tail.legatoFromID = head.id; tail.legatoFromPreviousLoop = true
                segments[original.id, default: []].append(result.count)
                result.append(tail)
            }
            // Preserve a previously hidden end at its original (hidden) coordinates.
            if original.durationBeats > audibleDuration {
                guard let id = newID() else { return nil }
                var hidden = original
                hidden.id = id; hidden.startBeat = length
                hidden.durationBeats = original.startBeat + original.durationBeats - length
                hidden.legatoFromID = nil; hidden.legatoFromPreviousLoop = false
                result.append(hidden)
            }
            guard result.count <= FreeSynthPatternEditing.capacity else { return nil }
        }
        // Relink original slides to the segment which reaches the shifted arrival.
        let byID = Dictionary(source.notes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for original in source.notes {
            guard let arrival = segments[original.id]?.first, let predecessorID = original.legatoFromID,
                  let predecessor = byID[predecessorID], let preceding = segments[predecessorID] else { continue }
            let originallyConnected = original.legatoFromPreviousLoop
                ? original.startBeat == 0 && predecessor.startBeat + predecessor.durationBeats == length
                : predecessor.startBeat <= original.startBeat && predecessor.startBeat + predecessor.durationBeats >= original.startBeat
            guard originallyConnected else { continue }
            let start = result[arrival].startBeat
            let previousLoop = start == 0
            if let index = preceding.first(where: {
                let note = result[$0]
                guard note.id != result[arrival].id || previousLoop else { return false }
                return previousLoop ? note.startBeat + note.durationBeats == length
                    : note.startBeat <= start && note.startBeat + note.durationBeats >= start
            }) {
                result[arrival].legatoFromID = result[index].id
                result[arrival].legatoFromPreviousLoop = previousLoop
            }
        }
        return result.count <= FreeSynthPatternEditing.capacity ? result : nil
    }
}
