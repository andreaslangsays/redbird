import Foundation

/// Global Pattern Clipboard for authentic Copy & Paste operations across slots and units.
public final class PatternClipboard {
    public static let shared = PatternClipboard()
    
    public var copiedTB303: TB303Pattern?
    public var copiedTR808: TR808Pattern?
    public var copiedTR909: TR909Pattern?
    
    private init() {}
    
    public func copy(_ pattern: TB303Pattern) {
        copiedTB303 = pattern
    }
    
    public func copy(_ pattern: TR808Pattern) {
        copiedTR808 = pattern
    }
    
    public func copy(_ pattern: TR909Pattern) {
        copiedTR909 = pattern
    }
}

/// Authentic Redbird Pattern Operations (Randomize, Clear, Shift, Copy, Paste)
public enum PatternOperations {
    
    // MARK: - TB-303 Pattern Operations
    
    /// Clears all notes in a TB-303 pattern.
    public static func clearTB303(pattern: inout TB303Pattern, engine: SynthEngineKind = .tb303) {
        if pattern.mode == .free || (pattern.engineOverride ?? engine) != .tb303 {
            pattern.freeNotes = []
        } else {
            pattern.steps = TB303Pattern.empty().steps
        }
    }

    /// Generates an authentic Roland TB-303 Acid pattern.
    /// Uses minor pentatonic / blues scales with classic acid octave, accent, and slide distribution.
    public static func randomizeTB303(pattern: inout TB303Pattern, keyRoot: Int = 0, engine: SynthEngineKind = .tb303) {
        // Authentic acid minor pentatonic + blue note: [0, 3, 5, 6, 7, 10]
        let scale = [0, 3, 5, 6, 7, 10]
        let octaves = [-1, 0, 0, 0, 1] // Favor base octave, occasional low or high
        
        guard pattern.steps.count == TB303Pattern.stepCapacity, (1...TB303Pattern.stepCapacity).contains(pattern.stepCount) else { return }
        var newSteps = pattern.steps
        for i in 0..<pattern.stepCount {
            let isRest = (i % 4 != 0) && (Double.random(in: 0...1) < 0.22)
            let noteIdx = scale.randomElement() ?? 0
            let note = (keyRoot + noteIdx) % 12
            let octave = octaves.randomElement() ?? 0
            let accent = (Double.random(in: 0...1) < 0.30)
            let slide = !isRest && (Double.random(in: 0...1) < 0.25)
            
            newSteps[i] = TB303Step(
                stepIndex: i,
                note: note,
                octave: octave,
                isAccent: accent,
                isSlide: slide,
                isRest: isRest
            )
        }
        if pattern.mode == .free || (pattern.engineOverride ?? engine) != .tb303 {
            // Use the existing generator and legacy conversion for the visible free
            // representation, keeping the hidden 303 steps and shared loop geometry.
            let generated = TB303Pattern(steps: newSteps, stepCount: pattern.stepCount, isTriplet: pattern.isTriplet,
                                       mode: pattern.mode, freeLengthBeats: pattern.freeLengthBeats)
            pattern.freeNotes = FreeSynthPatternEditing.audibleNotes(generated)
        } else {
            pattern.steps = newSteps
        }
    }
    
    /// Shifts TB-303 pattern steps left or right by N steps.
    @discardableResult
    public static func shiftTB303(pattern: inout TB303Pattern, steps: Int) -> Bool {
        let count = pattern.stepCount
        guard (try? FreeSynthPatternEditing.validate(pattern)) != nil,
              var result = SynthPatternShift.shifted(pattern, steps: steps) else { return false }
        let offset = ((steps % count) + count) % count
        var shifted = pattern.steps
        for i in 0..<count {
            let src = (i + count - offset) % count
            var step = pattern.steps[src]
            step.stepIndex = i
            shifted[i] = step
        }
        result.steps = shifted
        guard (try? FreeSynthPatternEditing.validate(result)) != nil else { return false }
        pattern = result
        return true
    }
    
    // MARK: - TR-808 Pattern Operations
    
    /// Clears all drum hits in a TR-808 pattern.
    public static func clearTR808(pattern: inout TR808Pattern) {
        pattern.steps = TR808Pattern.empty().steps
    }
    
    /// Generates an authentic Roland TR-808 rhythm groove (Bass drum, Snare, Hi-hats, Percussion).
    public static func randomizeTR808(pattern: inout TR808Pattern) {
        var p = TR808Pattern.empty()
        
        // 0: Accent, 1: BD, 2: SD, 3: LT, 4: MT, 5: HT, 6: RS, 7: CP, 8: CB, 9: CY, 10: OH, 11: CH
        
        // BD: 1, 5, 9, 13 plus syncopated hits
        p.setStep(instrument: 1, step: 0, on: true)
        p.setStep(instrument: 1, step: 8, on: true)
        if Bool.random() { p.setStep(instrument: 1, step: 4, on: true) }
        if Bool.random() { p.setStep(instrument: 1, step: 10, on: true) }
        if Bool.random() { p.setStep(instrument: 1, step: 14, on: true) }
        if Double.random(in: 0...1) < 0.4 { p.setStep(instrument: 1, step: 6, on: true) }
        
        // SD: steps 4 and 12 (beats 2 and 4)
        p.setStep(instrument: 2, step: 4, on: true)
        p.setStep(instrument: 2, step: 12, on: true)
        if Double.random(in: 0...1) < 0.3 { p.setStep(instrument: 2, step: 15, on: true) }
        
        // CH: steady 16ths or 8ths
        for s in 0..<16 {
            if s % 2 == 0 || Double.random(in: 0...1) < 0.75 {
                p.setStep(instrument: 11, step: s, on: true)
            }
        }
        
        // OH: offbeats 2, 6, 10, 14
        let ohSteps = [2, 6, 10, 14]
        for s in ohSteps {
            if Double.random(in: 0...1) < 0.6 {
                p.setStep(instrument: 10, step: s, on: true)
                p.setStep(instrument: 11, step: s, on: false) // choke CH
            }
        }
        
        // Handclap on beat 2 & 4
        if Bool.random() {
            p.setStep(instrument: 7, step: 4, on: true)
            p.setStep(instrument: 7, step: 12, on: true)
        }
        
        // Cowbell syncopation
        if Double.random(in: 0...1) < 0.5 {
            p.setStep(instrument: 8, step: 3, on: true)
            p.setStep(instrument: 8, step: 9, on: true)
            p.setStep(instrument: 8, step: 11, on: true)
        }
        
        // Accent: on steps 0, 4, 8, 12
        p.setStep(instrument: 0, step: 0, on: true)
        p.setStep(instrument: 0, step: 8, on: true)
        if Bool.random() { p.setStep(instrument: 0, step: 4, on: true) }
        if Bool.random() { p.setStep(instrument: 0, step: 12, on: true) }
        
        let count = max(0, min(64, pattern.stepCount))
        for instrument in 0..<min(12, pattern.steps.count) {
            for step in 0..<min(count, pattern.steps[instrument].count) {
                pattern.steps[instrument][step] = p.steps[instrument][step % 16]
            }
        }
    }
    
    /// Shifts TR-808 pattern steps by N steps.
    public static func shiftTR808(pattern: inout TR808Pattern, steps: Int) {
        let count = pattern.stepCount
        guard (1...TR808Pattern.stepCapacity).contains(count), pattern.steps.count == 12,
              pattern.steps.allSatisfy({ $0.count == TR808Pattern.stepCapacity }) else { return }
        let offset = ((steps % count) + count) % count
        for inst in 0..<12 {
            var shifted = pattern.steps[inst]
            for i in 0..<count {
                let src = (i + count - offset) % count
                shifted[i] = pattern.steps[inst][src]
            }
            pattern.steps[inst] = shifted
        }
    }
    
    // MARK: - TR-909 Pattern Operations
    
    /// Clears all drum hits in a TR-909 pattern.
    public static func clearTR909(pattern: inout TR909Pattern) {
        pattern.steps = TR909Pattern.empty().steps
    }
    
    /// Generates an authentic Roland TR-909 club techno / house rhythm with accents and flams.
    public static func randomizeTR909(pattern: inout TR909Pattern) {
        var p = TR909Pattern()
        
        // 0: Accent, 1: BD, 2: SD, 3: LT, 4: MT, 5: HT, 6: RS, 7: CP, 8: CC, 9: RC, 10: OH, 11: CH
        
        // BD: 4-on-the-floor (0, 4, 8, 12) with accents (2)
        for s in stride(from: 0, to: 16, by: 4) {
            p.setStep(instrument: 1, step: s, value: 2) // accented BD
        }
        // Occasional ghost BD on 14
        if Double.random(in: 0...1) < 0.45 {
            p.setStep(instrument: 1, step: 14, value: 1)
        }
        
        // SD: Beats 2 & 4 (steps 4 and 12)
        p.setStep(instrument: 2, step: 4, value: 2)
        p.setStep(instrument: 2, step: 12, value: 2)
        // 16th snare fill on step 15 (flam or normal)
        if Double.random(in: 0...1) < 0.4 {
            p.setStep(instrument: 2, step: 15, value: Bool.random() ? 3 : 1)
        }
        
        // Handclap
        p.setStep(instrument: 7, step: 4, value: 2)
        p.setStep(instrument: 7, step: 12, value: 2)
        
        // Hi-Hats: 16ths CH with OH on the offbeats (2, 6, 10, 14)
        for s in 0..<16 {
            if s % 4 == 2 {
                p.setStep(instrument: 10, step: s, value: 2) // Accented Open Hat
            } else {
                p.setStep(instrument: 11, step: s, value: (s % 2 == 0) ? 2 : 1) // Closed Hat
            }
        }
        
        // Ride Cymbal pattern
        if Bool.random() {
            for s in stride(from: 0, to: 16, by: 2) {
                p.setStep(instrument: 9, step: s, value: (s % 4 == 0) ? 2 : 1)
            }
        }
        
        // Crash on step 0
        p.setStep(instrument: 8, step: 0, value: 2)
        
        // Global Accent
        p.setStep(instrument: 0, step: 0, value: 2)
        p.setStep(instrument: 0, step: 8, value: 2)
        
        let count = max(0, min(64, pattern.stepCount))
        for instrument in 0..<min(12, pattern.steps.count) {
            for step in 0..<min(count, pattern.steps[instrument].count) {
                pattern.steps[instrument][step] = p.steps[instrument][step % 16]
            }
        }
    }
    
    /// Shifts TR-909 pattern steps by N steps.
    public static func shiftTR909(pattern: inout TR909Pattern, steps: Int) {
        let count = pattern.stepCount
        guard (1...TR909Pattern.stepCapacity).contains(count), pattern.steps.count == 12,
              pattern.steps.allSatisfy({ $0.count == TR909Pattern.stepCapacity }) else { return }
        let offset = ((steps % count) + count) % count
        for inst in 0..<12 {
            var shifted = pattern.steps[inst]
            for i in 0..<count {
                let src = (i + count - offset) % count
                shifted[i] = pattern.steps[inst][src]
            }
            pattern.steps[inst] = shifted
        }
    }
}
