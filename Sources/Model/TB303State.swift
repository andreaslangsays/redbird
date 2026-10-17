import RedbirdCore
import Foundation
import Combine

/// Dedicated reactive state model for a TB-303 Synthesizer Unit
public final class TB303State: ObservableObject {
    @Published public private(set) var effectiveEngineKind: SynthEngineKind = .tb303
    @Published public private(set) var playingPatternIndex: Int?

    /// Completed renderer telemetry only. Never invokes the sound/pattern callbacks.
    public func updateSynthPlayback(engine: SynthEngineKind, pattern: Int?) {
        if effectiveEngineKind != engine { effectiveEngineKind = engine }
        if playingPatternIndex != pattern { playingPatternIndex = pattern }
    }
    /// Telemetry reports the actual kind, but not latched override provenance.
    /// Keep selected binding and pending target in their separate controls.
    public var activeEngineText: String { "Aktiv: \(effectiveEngineKind.title)" }
    public var pendingEngineText: String? {
        guard let playingPatternIndex else { return nil }
        let target = currentPattern.engineOverride ?? engineKind
        guard playingPatternIndex != activePatternIndex || target != effectiveEngineKind else { return nil }
        let bank = String(UnicodeScalar(65 + selectedBank)!)
        return "Vorgemerkt: \(bank)\(selectedPatternInBank + 1) · \(target.title)"
    }
    @Published public var engineKind: SynthEngineKind = .tb303
    @Published public var attack: Float = 0.01
    @Published public var release: Float = 0.2
    @Published public var sustain: Float = 0.75
    @Published public var shape: Float = 0.5
    @Published public var spread: Float = 0.35
    @Published public var motion: Float = 0.3
    public var synthPatch: SynthPatch {
        get { var p=SynthPatch();p.kind=engineKind;p.attack=attack;p.release=release;p.sustain=sustain;p.shape=shape;p.spread=spread;p.motion=motion;return p }
        set { attack=newValue.attack;release=newValue.release;sustain=newValue.sustain;shape=newValue.shape;spread=newValue.spread;motion=newValue.motion;engineKind=newValue.kind }
    }
    public let unitId: Int
    
    public var controlRanges = Array(repeating: NormalizedControlRange(), count: 6)
    // Front Panel Knobs (normalized 0.0 to 1.0)
    @Published public var tune: Float = 0.5 { didSet { let bounded = controlRanges[0].clamp(tune); if bounded != tune { tune = bounded } } }
    @Published public var cutoff: Float = 0.5 { didSet { let bounded = controlRanges[1].clamp(cutoff); if bounded != cutoff { cutoff = bounded } } }
    @Published public var resonance: Float = 0.5 { didSet { let bounded = controlRanges[2].clamp(resonance); if bounded != resonance { resonance = bounded } } }
    @Published public var envMod: Float = 0.5 { didSet { let bounded = controlRanges[3].clamp(envMod); if bounded != envMod { envMod = bounded } } }
    @Published public var decay: Float = 0.5 { didSet { let bounded = controlRanges[4].clamp(decay); if bounded != decay { decay = bounded } } }
    @Published public var accent: Float = 0.5 { didSet { let bounded = controlRanges[5].clamp(accent); if bounded != accent { accent = bounded } } }
    
    // Waveform: 0 = Sawtooth, 1 = Square
    @Published public var waveform: TB303Waveform = .sawtooth
    
    // Sequencer Editing State
    @Published public var selectedBank: Int = 0 { // 0=A, 1=B, 2=C, 3=D
        didSet {
            clampEditStep()
            onPatternChanged?(currentPattern); onSelectionChanged?()
        }
    }
    @Published public var selectedPatternInBank: Int = 0 { // 0..7
        didSet {
            clampEditStep()
            onPatternChanged?(currentPattern); onSelectionChanged?()
        }
    }
    @Published public var editStepIndex: Int = 0 // 0..15 (Steps 1..16)
    @Published public var isPitchMode: Bool = false
    @Published public var snap: SynthSnap = .off
    
    // Patterns (32 patterns: 4 banks x 8 patterns)
    @Published public var patterns: [TB303Pattern] = (0..<32).map { _ in TB303Pattern() } {
        didSet {
            clampEditStep()
            onPatternChanged?(currentPattern)
            if let changed = onPatternSlotsChanged {
                changed(patterns.indices.filter { !oldValue.indices.contains($0) || patterns[$0] != oldValue[$0] })
            }
        }
    }
    
    // Mixer Strip
    @Published public var volume: Float = 0.8
    @Published public var pan: Float = 0.5 // 0.0 (L) .. 0.5 (C) .. 1.0 (R)
    @Published public var delaySend: Float = 0.0
    @Published public var isMixOn: Bool = true
    @Published public var distOn: Bool = false
    @Published public var pcfOn: Bool = false
    @Published public var compOn: Bool = false
    
    // Callback to push audio parameters to DSP voice
    public var onParameterChanged: ((TB303State) -> Void)?
    // Direct zero-latency callback to audio engine thread cache
    public var onSelectionChanged: (() -> Void)?
    public var onPatternSlotsChanged: (([Int]) -> Void)?
    public var onPatternChanged: ((TB303Pattern) -> Void)?
    
    public init(unitId: Int = 1) {
        self.unitId = unitId
        setupDefaultAcidPattern()
    }
    
    public var activePatternIndex: Int {
        selectedBank * 8 + selectedPatternInBank
    }
    
    public var currentPattern: TB303Pattern {
        get {
            let idx = activePatternIndex
            guard idx < patterns.count else { return TB303Pattern() }
            return patterns[idx]
        }
        set {
            let idx = activePatternIndex
            if idx < patterns.count {
                patterns[idx] = newValue
            }
        }
    }
    
    public var currentEditStep: TB303Step {
        get {
            let pat = currentPattern
            guard editStepIndex < pat.steps.count else {
                return TB303Step(stepIndex: editStepIndex)
            }
            return pat.steps[editStepIndex]
        }
        set {
            var pat = currentPattern
            if editStepIndex < pat.steps.count {
                pat.steps[editStepIndex] = newValue
                currentPattern = pat
            }
        }
    }
    
    private func clampEditStep() {
        let bounded = max(0, min(editStepIndex, currentPattern.stepCount - 1))
        if editStepIndex != bounded { editStepIndex = bounded }
    }

    // MARK: - Step Actions
    @discardableResult public func setPitchForCurrentStep(_ note: Int) -> TB303Step {
        var step = currentEditStep
        step.note = note
        step.isRest = false // Playing note automatically enables it
        currentEditStep = step
        
        if isPitchMode {
            advanceStep(forward: true)
        }
        return step
    }
    
    public func toggleRestForCurrentStep() {
        var step = currentEditStep
        step.isRest.toggle()
        currentEditStep = step
    }
    
    public func toggleDownForCurrentStep() {
        var step = currentEditStep
        step.isDown.toggle()
        currentEditStep = step
    }
    
    public func toggleUpForCurrentStep() {
        var step = currentEditStep
        step.isUp.toggle()
        currentEditStep = step
    }
    
    public func toggleAccentForCurrentStep() {
        var step = currentEditStep
        step.isAccent.toggle()
        currentEditStep = step
    }
    
    public func toggleSlideForCurrentStep() {
        var step = currentEditStep
        step.isSlide.toggle()
        currentEditStep = step
    }
    
    public func advanceStep(forward: Bool) {
        let maxSteps = max(1, min(64, currentPattern.stepCount))
        if forward {
            editStepIndex = (editStepIndex + 1) % maxSteps
        } else {
            editStepIndex = (editStepIndex - 1 + maxSteps) % maxSteps
        }
    }
    
    public func togglePitchMode() {
        isPitchMode.toggle()
        if isPitchMode {
            // Manual Page 153: If you activate Pitch mode, you return to the first step
            editStepIndex = 0
        }
    }
    
    public func clearCurrentPattern() {
        PatternOperations.clearTB303(pattern: &currentPattern, engine: engineKind)
    }
    
    private func setupDefaultAcidPattern() {
        var steps: [TB303Step] = []
        let rawPattern: [(note: Int, oct: Int, acc: Bool, sli: Bool, rest: Bool)] = [
            (0, 0, true, false, false),   // C2 (Acc)
            (0, 0, false, false, false),  // C2
            (0, 1, true, true, false),    // C3 (Acc, Slide)
            (0, 0, false, false, false),  // C2
            (3, 0, false, false, false),  // D#2
            (3, 0, true, true, false),    // D#2 (Acc, Slide)
            (5, 0, false, false, false),  // F2
            (7, 0, true, false, false),   // G2 (Acc)
            (0, 0, false, false, false),  // C2
            (0, 0, false, true, false),   // C2 (Slide)
            (10, 0, true, false, false),  // A#2 (Acc)
            (0, 0, false, false, true),   // Rest
            (3, 0, false, false, false),  // D#2
            (5, 0, true, true, false),    // F2 (Acc, Slide)
            (7, 0, false, false, false),  // G2
            (0, 0, false, false, true)    // Rest
        ]
        
        for (i, p) in rawPattern.enumerated() {
            steps.append(TB303Step(stepIndex: i, note: p.note, octave: p.oct, isAccent: p.acc, isSlide: p.sli, isRest: p.rest))
        }
        patterns[0] = TB303Pattern(steps: steps, stepCount: 16, isTriplet: false)
    }
}
