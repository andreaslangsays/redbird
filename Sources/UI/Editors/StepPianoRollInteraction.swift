import Foundation
import CoreGraphics
import RedbirdCore

/// Classic steps keep their discrete placement and gate; a preview never overwrites a neighbour.
struct StepPianoRollEditorState {
    private struct Gesture {
        let start: CGPoint
        let pattern: TB303Pattern
        let patternIndex: Int
        let step: Int
        let inserting: Bool
        let resizing: Bool
    }
    private var gesture: Gesture?
    private(set) var selectedStep: Int?
    private(set) var preview: TB303Pattern?
    private(set) var insertionGate: Float = 0.6

    mutating func begin(at point: CGPoint, pattern: TB303Pattern, patternIndex: Int, columnWidth: CGFloat, noteHeight: CGFloat) {
        let index = Int(floor(point.x / columnWidth))
        guard point.x >= 0, point.y >= 0, point.y < 37 * noteHeight,
              pattern.steps.indices.contains(index), index < pattern.stepCount else { return }
        let step = pattern.steps[index]
        let midi = 60 - Int(point.y / noteHeight)
        // The empty part of an occupied step cannot replace the existing note.
        // Match the minimum painted width, so tiny gates retain a usable body and handle.
        let width = max(7, columnWidth * CGFloat(step.isSlide ? 1 : step.gateFraction))
        let hit = !step.isRest && step.midiNoteNumber == midi && point.x <= CGFloat(index) * columnWidth + width + 1
        guard step.isRest || hit else { selectedStep = nil; return }
        let resize = hit && !step.isSlide && point.x >= CGFloat(index) * columnWidth + width - min(6, width * 0.4)
        selectedStep = hit ? index : nil
        if hit { insertionGate = step.gateFraction }
        gesture = Gesture(start: point, pattern: pattern, patternIndex: patternIndex, step: index, inserting: !hit, resizing: resize)
    }

    mutating func update(at point: CGPoint, patternIndex: Int, columnWidth: CGFloat, noteHeight: CGFloat) {
        guard let g = gesture else { return }
        guard g.patternIndex == patternIndex else { reset(); return }
        let dx = point.x - g.start.x, dy = point.y - g.start.y
        var pattern = g.pattern
        var step = pattern.steps[g.step]
        if g.inserting {
            guard abs(dy) < 4 || abs(dx) >= 4 else { preview = nil; return }
            let midi = max(24, min(60, 60 - Int(g.start.y / noteHeight)))
            let octave = midi < 36 ? -1 : midi >= 48 ? 1 : 0
            step.note = midi - 36 - octave * 12; step.octave = octave; step.isRest = false
            step.gateFraction = abs(dx) >= 4 ? Float(max(0.05, min(1, (point.x - CGFloat(g.step) * columnWidth) / columnWidth))) : insertionGate
            pattern.steps[g.step] = step
        } else if g.resizing {
            if abs(dx) >= 4 {
                step.gateFraction = Float(max(0.05, min(1, CGFloat(step.gateFraction) + dx / columnWidth)))
                pattern.steps[g.step] = step
            }
        } else if hypot(dx, dy) >= 4 {
            let destination = max(0, min(pattern.stepCount - 1, g.step + Int((dx / columnWidth).rounded())))
            if destination == g.step || pattern.steps[destination].isRest {
                let midi = max(24, min(60, step.midiNoteNumber - Int((dy / noteHeight).rounded())))
                let octave = midi < 36 ? -1 : midi >= 48 ? 1 : 0
                step.note = midi - 36 - octave * 12; step.octave = octave; step.stepIndex = destination
                pattern.steps[g.step].isRest = true
                pattern.steps[destination] = step
            }
        }
        preview = pattern
    }

    mutating func end(at point: CGPoint, patternIndex: Int, columnWidth: CGFloat, noteHeight: CGFloat, currentPattern: TB303Pattern? = nil) -> TB303Pattern? {
        // Recording and other edits take priority over a stale gesture snapshot.
        if let currentPattern, let gesture, currentPattern != gesture.pattern { cancel(); return nil }
        update(at: point, patternIndex: patternIndex, columnWidth: columnWidth, noteHeight: noteHeight)
        defer { gesture = nil; preview = nil }
        guard let g = gesture, let result = preview else { return nil }
        let destination = max(0, min(result.stepCount - 1, g.step + Int(((point.x - g.start.x) / columnWidth).rounded())))
        selectedStep = !g.inserting && !g.resizing && destination != g.step && g.pattern.steps[destination].isRest ? destination : g.step
        if let selectedStep { insertionGate = result.steps[selectedStep].gateFraction }
        return result
    }
    mutating func cancel() { gesture = nil; preview = nil }
    mutating func reset() { cancel(); selectedStep = nil }
}
