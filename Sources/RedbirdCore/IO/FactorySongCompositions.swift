import Foundation
import RedbirdNativeEngine

/// Original four-bar compositions, built on document load rather than the audio
/// thread. A1 is the main groove; A2 adds movement, A3 is a breakdown, A4 a fill.
/// All other slots start empty, ready for the listener's own variations.
enum FactorySongCompositions {
    private struct Score {
        let bpm: Float
        let bass, lead: SynthEngineKind
        let roots: [Int]
        let bassLine, melody: [Int]
        let cutoff, resonance, leadCutoff: Float
    }
    static func make(_ preset: FactorySongPreset) -> RackSongDocument? {
        let score: Score
        switch preset {
        case .redbirdDefault, .silentDefault: return nil
        case .neonAcid:
            score = Score(bpm: 132, bass: .tb303, lead: .mini3, roots: [36,36,39,43],
                bassLine: [0,-1,0,12,0,-1,7,10,0,0,-1,3,7,-1,10,7],
                melody: [12,-1,-1,15,-1,-1,19,-1,22,-1,19,-1,-1,15,-1,10],
                cutoff: 0.48, resonance: 0.72, leadCutoff: 0.49)
        case .voltageSteps:
            score = Score(bpm: 118, bass: .fm2, lead: .tb303, roots: [36,36,43,41],
                bassLine: [0,-1,-1,0,-1,-1,7,-1,0,-1,12,-1,-1,10,-1,7],
                melody: [12,-1,19,-1,-1,15,-1,10,12,-1,-1,22,-1,19,15,-1],
                cutoff: 0.57, resonance: 0.27, leadCutoff: 0.44)
        case .afterhoursKeys:
            score = Score(bpm: 124, bass: .mini3, lead: .junoDCO, roots: [36,44,41,43],
                bassLine: [0,-1,0,-1,-1,-1,7,-1,12,-1,7,-1,-1,10,7,-1],
                melody: [0,3,7,10], cutoff: 0.42, resonance: 0.26, leadCutoff: 0.55)
        case .echoHarbour:
            score = Score(bpm: 92, bass: .tb303, lead: .wavetable, roots: [38,38,43,45],
                bassLine: [0,-1,-1,-1,-1,-1,7,-1,0,-1,-1,12,-1,-1,-1,7],
                melody: [0,3,7], cutoff: 0.33, resonance: 0.34, leadCutoff: 0.48)
        case .glassSkyline:
            score = Score(bpm: 108, bass: .supersaw, lead: .fm2, roots: [38,46,41,45],
                bassLine: [0,-1,-1,7,-1,-1,12,-1,7,-1,3,-1,0,-1,-1,7],
                melody: [12,-1,19,-1,15,-1,22,-1,24,-1,22,19,-1,15,14,-1],
                cutoff: 0.46, resonance: 0.25, leadCutoff: 0.64)
        }
        var bass = Array(repeating: TB303Pattern.empty(), count: 32)
        var lead = bass
        var drums808 = Array(repeating: TR808Pattern.empty(), count: 32)
        var drums909 = Array(repeating: TR909Pattern.empty(), count: 32)
        for variation in 0..<4 {
            bass[variation] = bassPattern(score, variation: variation)
            lead[variation] = leadPattern(score, preset: preset, variation: variation)
            (drums808[variation], drums909[variation]) = drums(preset, variation: variation)
        }
        var values = Dictionary(uniqueKeysWithValues: ParameterID.allCases.compactMap { id -> (ParameterID, Float)? in
            guard let native = id.nativeParameter else { return nil }
            return (id, native.defaultValue)
        })
        let controls: [(ParameterID, Float)] = [
            (.tempo, score.bpm), (.shuffle, preset == .afterhoursKeys ? 0.14 : preset == .echoHarbour ? 0.08 : 0),
            (.s1Cutoff, score.cutoff), (.s1Resonance, score.resonance), (.s1EnvMod, 0.43), (.s1Decay, 0.36),
            (.s1Accent, 0.58), (.s1Pan, 0.43),
            (.s2Cutoff, score.leadCutoff), (.s2Resonance, 0.32), (.s2EnvMod, 0.25), (.s2Decay, 0.46),
            (.s2Accent, 0.48), (.s2Pan, 0.58),
            (.s2Waveform, score.lead == .tb303 ? 1 : 0),
            (.d8BdDecay, 0.43),
            (.fxDelayOn, 1), (.fxDelaySteps, preset == .echoHarbour ? 6 : 3),
            (.fxDelayFeedback, preset == .echoHarbour ? 0.42 : 0.23),
        ]
        for (id, value) in controls { values[id] = value }
        // Author the mix in physical gains, then encode original ReBirth knobs.
        // This keeps percussion present without changing the engine's common law.
        let mix: [(ParameterID, Float)] = [
            (.s1Volume, 0.55), (.s2Volume, preset == .neonAcid ? 0.36 : 0.43),
            (.d8Volume, 0.75), (.d9Volume, 0.70), (.fxMasterVolume, 0.40), // master has 2x gain
            (.d8BdLevel, 0.70), (.d8SdLevel, 0.45), (.d8ChLevel, 0.16), (.d8OhLevel, 0.15),
            (.d8RsLevel, 0.23), (.d8CpLevel, 0.23), (.d8LtLevel, 0.40), (.d8MtLevel, 0.40),
            (.d8HtLevel, 0.40), (.d8CbLevel, 0.30), (.d8CyLevel, 0.25),
            (.d9BdLevel, 0.64), (.d9SdLevel, 0.34), (.d9CpLevel, 0.30), (.d9HhLevel, 0.18),
            (.d9LtLevel, 0.40), (.d9MtLevel, 0.40), (.d9HtLevel, 0.40), (.d9RsLevel, 0.25),
            (.d9RcLevel, 0.10), (.d9CcLevel, 0.13),
            (.s1DelaySend, 0), (.s2DelaySend, preset == .echoHarbour ? 0.34 : 0.16),
            (.d8DelaySend, preset == .echoHarbour ? 0.10 : 0), (.d9DelaySend, 0)
        ]
        let faders: Set<ParameterID> = [.s1Volume,.s2Volume,.d8Volume,.d9Volume,.fxMasterVolume,
            .s1DelaySend,.s2DelaySend,.d8DelaySend,.d9DelaySend]
        for (id, gain) in mix {
            values[id] = faders.contains(id) ? originalMixControl(gain: gain) : (sqrt(gain)*127).rounded()/127
        }
        let parameters = ParameterID.allCases.compactMap { id -> StoredParameter? in
            guard let native = id.nativeParameter else { return nil }
            return StoredParameter(address: UInt32(native.rawValue), value: values[id]!)
        }
        var document = RackSongDocument(title: preset.title, patterns303One: bass, patterns303Two: lead,
            patterns808: drums808, patterns909: drums909, selections: [0,0,0,0], parameters: parameters)
        document.synthPatches = [patch(score.bass, lead: false), patch(score.lead, lead: true)]
        return document
    }
    private static func originalMixControl(gain: Float) -> Float {
        guard gain > 0 else { return 0 }
        for code in 1...127 {
            let high = redbird_control_mixer_gain(Float(code)/127)
            if high >= gain {
                let low = redbird_control_mixer_gain(Float(code-1)/127)
                return Float(gain-low < high-gain ? code-1 : code)/127
            }
        }
        return 1
    }
    private static func patch(_ kind: SynthEngineKind, lead: Bool) -> SynthPatch {
        var patch = SynthPatch(); patch.kind = kind
        patch.attack = lead ? 0.025 : 0.005; patch.release = lead ? 0.21 : 0.055
        patch.sustain = lead ? 0.60 : 0.70
        patch.shape = kind == .fm2 ? 0.32 : kind == .wavetable ? 0.57 : 0.44
        patch.spread = kind == .supersaw ? 0.32 : kind == .fm2 ? 0.21 : 0.28
        patch.motion = kind == .junoDCO ? 0.48 : kind == .supersaw ? 0.55 : 0.28
        return patch
    }
    private static func bassPattern(_ score: Score, variation: Int) -> TB303Pattern {
        var steps = (0..<64).map { TB303Step(stepIndex: $0, isRest: true) }
        var notes: [SynthNoteEvent] = []
        for bar in 0..<4 { for cell in 0..<16 {
            var interval = score.bassLine[cell]
            if variation == 1 && bar % 2 == 1 && cell == 14 { interval = 12 }
            if variation == 2 && cell % 4 != 0 { continue }
            if variation == 3 && bar == 3 && cell >= 12 { interval = [0,7,10,12][cell-12] }
            guard interval >= 0 else { continue }
            let index = bar*16+cell, midi = min(60,score.roots[bar]+interval)
            steps[index] = classicStep(midi: midi, index: index, accent: cell % 4 == 0 || cell == 11,
                slide: score.bass == .tb303 && cell % 8 == 6)
            steps[index].gateFraction = cell % 4 == 0 ? 0.78 : 0.56
            notes.append(SynthNoteEvent(id: UInt32(index+1), midiNote: UInt8(midi), startBeat: Double(index)/4,
                durationBeats: cell % 4 == 0 ? 0.39 : 0.17, velocity: cell % 4 == 0 ? 0.83 : 0.66))
        }}
        return TB303Pattern(steps: steps, stepCount: 64, freeNotes: score.bass == .tb303 ? nil : notes)
    }
    private static func leadPattern(_ score: Score, preset: FactorySongPreset, variation: Int) -> TB303Pattern {
        let chords = preset == .afterhoursKeys || preset == .echoHarbour
        var notes: [SynthNoteEvent] = []
        for bar in 0..<4 {
            // Keep the Electro lead in the classic 303's 24–60 MIDI range.
            let root = score.roots[bar]+(score.lead == .tb303 ? 0 : 12)
            if chords {
                let beats: [Double] = preset == .afterhoursKeys ? [0.5,2.5] : [1,3]
                for (hit, beat) in beats.enumerated() where variation != 2 || hit == 0 {
                    for interval in score.melody {
                        let start = Double(bar*4)+beat+(variation == 1 ? 0.125 : 0)
                        notes.append(SynthNoteEvent(id: UInt32(notes.count+1), midiNote: UInt8(root+interval),
                            startBeat: start, durationBeats: preset == .echoHarbour ? 0.24 : 0.63,
                            velocity: Float(0.57-Double(hit)*0.08-Double(variation)*0.025)))
                    }
                }
                if variation == 3 && bar == 3 {
                    notes.append(SynthNoteEvent(id: UInt32(notes.count+1), midiNote: UInt8(root+14), startBeat: 15.5, durationBeats: 0.32, velocity: 0.55))
                }
            } else {
                for (cell, interval) in score.melody.enumerated() where interval >= 0 {
                    if variation == 2 && cell % 4 != 0 { continue }
                    let extra = variation == 1 && bar % 2 == 1 ? 12 : variation == 3 && bar == 3 && cell >= 12 ? 7 : 0
                    var midi = min(84,root+interval+extra)
                    if score.lead == .tb303 { while midi > 60 { midi -= 12 } }
                    notes.append(SynthNoteEvent(id: UInt32(notes.count+1), midiNote: UInt8(midi),
                        startBeat: Double(bar*4)+Double(cell)/4, durationBeats: cell % 4 == 0 ? 0.43 : 0.19,
                        velocity: Float(0.66-Double(cell%3)*0.055-Double(variation)*0.025)))
                }
            }
        }
        // The Electro lead uses classic 303 steps; modern engines use exact lengths.
        if score.lead == .tb303 {
            var steps = (0..<64).map { TB303Step(stepIndex: $0, isRest: true) }
            for note in notes {
                let i = Int(note.startBeat*4)
                steps[i] = classicStep(midi: Int(note.midiNote), index: i, accent: i%8 == 0, slide: i%8 == 6)
            }
            return TB303Pattern(steps: steps, stepCount: 64)
        }
        return TB303Pattern(steps: (0..<64).map { TB303Step(stepIndex: $0, isRest: true) }, stepCount: 64, freeNotes: notes)
    }
    private static func classicStep(midi: Int, index: Int, accent: Bool, slide: Bool) -> TB303Step {
        let octave = midi < 36 ? -1 : midi < 48 ? 0 : 1
        return TB303Step(stepIndex: index, note: midi-(36+octave*12), octave: octave, isAccent: accent, isSlide: slide)
    }
    private static func drums(_ preset: FactorySongPreset, variation: Int) -> (TR808Pattern, TR909Pattern) {
        var a = TR808Pattern(stepCount: 64), b = TR909Pattern(stepCount: 64)
        for bar in 0..<4 { for cell in 0..<16 {
            let i = bar*16+cell
            let fourFloor = preset == .neonAcid || preset == .afterhoursKeys
            let kick = fourFloor ? cell%4 == 0 : preset == .voltageSteps ? [0,6,10].contains(cell) : preset == .echoHarbour ? [0,10].contains(cell) : [0,8,11].contains(cell)
            if kick && !(variation == 2 && bar%2 == 1) {
                if preset == .afterhoursKeys || preset == .neonAcid { b.steps[1][i] = 2 }
                else { a.steps[1][i] = true }
            }
            if preset == .echoHarbour ? cell == 8 : [4,12].contains(cell) {
                b.steps[preset == .afterhoursKeys ? 7 : 2][i] = 2
            }
            if variation != 2 && cell%2 == 0 { a.steps[11][i] = true }
            if cell%4 == 2 && variation != 2 { b.steps[9][i] = 1 }
            if [3,11].contains(cell) { a.steps[6][i] = true }
            if cell%4 == 0 { a.steps[0][i] = true }
            if variation == 1 && cell == 15 { b.steps[2][i] = 1 }
            if variation == 3 && bar == 3 && cell >= 12 { b.steps[3+(cell%3)][i] = cell == 15 ? 3 : 1 }
            if variation == 3 && bar == 0 && cell == 0 { b.steps[10][i] = 1 }
        }}
        return (a,b)
    }
}
