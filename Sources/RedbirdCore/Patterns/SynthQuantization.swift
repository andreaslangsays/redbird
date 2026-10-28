import Foundation

public enum SynthQuantizationGrid: String, CaseIterable, Equatable, Identifiable {
    case off
    case whole
    case half
    case quarter
    case eighth
    case sixteenth
    case thirtySecond
    case sixtyFourth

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
        case .sixtyFourth: return "1/64"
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
        case .sixtyFourth: return 0.0625 * factor
        }
    }
}

/// Offline authoring transform. Half-grid ties round forward, matching drawing and recording.
public enum SynthQuantization {
    public static func quantized(pattern: TB303Pattern, grid: SynthQuantizationGrid, selectedNoteID: UInt32?, quantizeLengths: Bool) -> TB303Pattern {
        guard let step = grid.stepBeats(triplet: pattern.isTriplet),
              (try? FreeSynthPatternEditing.validate(pattern)) != nil else { return pattern }
        var result = FreeSynthPatternEditing.materialize(pattern)
        guard var notes = result.freeNotes else { return pattern }
        if let selectedNoteID, !notes.contains(where: { $0.id == selectedNoteID }) { return pattern }
        let end = pattern.durationBeats
        var changed: Set<UInt32> = []
        for index in notes.indices {
            let original = notes[index]
            guard selectedNoteID == nil || original.id == selectedNoteID,
                  original.startBeat < end else { continue }
            var length = original.durationBeats
            if quantizeLengths {
                // Keep explicit length quantization on the grid, including at the right boundary.
                let maximumSteps = floor(end / step)
                guard maximumSteps >= 1 else { continue }
                length = min(maximumSteps, max(1, (length / step).rounded())) * step
            }
            guard length <= end else { continue }
            let maximumStart = max(0, floor((end - length) / step + 1e-10))
            var gridIndex = min(maximumStart, max(0, (original.startBeat / step).rounded()))
            // Floating-point sums must also pass the document's strict end-bound validation.
            while gridIndex > 0 && gridIndex * step + length > end { gridIndex -= 1 }
            guard gridIndex * step + length <= end else { continue }
            notes[index].startBeat = gridIndex * step
            notes[index].durationBeats = length
            if notes[index] != original { changed.insert(original.id) }
        }
        let byID = Dictionary(uniqueKeysWithValues: notes.map { ($0.id, $0) })
        for index in notes.indices {
            guard let predecessorID = notes[index].legatoFromID,
                  changed.contains(notes[index].id) || changed.contains(predecessorID) else { continue }
            let current = notes[index]
            let valid: Bool
            if let predecessor = byID[predecessorID] {
                if current.legatoFromPreviousLoop {
                    valid = current.startBeat == 0 && predecessor.startBeat + predecessor.durationBeats == end
                } else {
                    valid = predecessor.id != current.id && predecessor.startBeat <= current.startBeat &&
                        predecessor.startBeat + predecessor.durationBeats >= current.startBeat
                }
            } else { valid = false }
            if !valid {
                notes[index].legatoFromID = nil
                notes[index].legatoFromPreviousLoop = false
            }
        }
        result.freeNotes = notes
        guard (try? FreeSynthPatternEditing.validate(result)) != nil else { return pattern }
        return result
    }
}
