import Foundation

/// Represents a single step in a TB-303 16-step pattern.
public struct TB303Step: Codable, Equatable, Identifiable {
    public var id: Int { stepIndex }
    public var stepIndex: Int
    
    /// Note index from 0 to 12 (0 = C, 1 = C#, 2 = D, ..., 11 = B, 12 = High C)
    public var note: Int
    
    /// Down octave flag (-1 octave when active)
    public var isDown: Bool
    
    /// Up octave flag (+1 octave when active)
    public var isUp: Bool
    
    /// Accent dynamic boost flag
    public var isAccent: Bool
    
    /// Slide / Portamento legato glide flag
    public var isSlide: Bool
    
    /// Rest flag: true = no sound (pause), false = note triggers
    public var gateFraction: Float = 0.6
    public var isRest: Bool
    
    /// Octave offset: -1 (Down), 0 (Normal), +1 (Up).
    /// Manual p. 44, 153: If both Down and Up are active simultaneously, effective octave is 0.
    public var octave: Int {
        get {
            if isUp && !isDown { return 1 }
            if isDown && !isUp { return -1 }
            return 0
        }
        set {
            isDown = (newValue < 0)
            isUp = (newValue > 0)
        }
    }
    
    public init(
        stepIndex: Int = 0,
        note: Int = 0,
        octave: Int = 0,
        isAccent: Bool = false,
        isSlide: Bool = false,
        isRest: Bool = false,
        isDown: Bool? = nil,
        isUp: Bool? = nil
    ) {
        self.stepIndex = stepIndex
        self.note = max(0, min(12, note))
        self.isAccent = isAccent
        self.isSlide = isSlide
        self.isRest = isRest
        if let d = isDown, let u = isUp {
            self.isDown = d
            self.isUp = u
        } else {
            self.isDown = (octave < 0)
            self.isUp = (octave > 0)
        }
    }
    
    enum CodingKeys: String, CodingKey {
        case stepIndex, note, octave, isAccent, isSlide, isRest, isDown, isUp, gateFraction
    }
    
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        stepIndex = try container.decode(Int.self, forKey: .stepIndex)
        note = try container.decode(Int.self, forKey: .note)
        gateFraction = try container.decodeIfPresent(Float.self, forKey: .gateFraction) ?? 0.6
        isAccent = try container.decode(Bool.self, forKey: .isAccent)
        isSlide = try container.decode(Bool.self, forKey: .isSlide)
        isRest = try container.decode(Bool.self, forKey: .isRest)
        
        if let d = try container.decodeIfPresent(Bool.self, forKey: .isDown),
           let u = try container.decodeIfPresent(Bool.self, forKey: .isUp) {
            isDown = d
            isUp = u
        } else {
            let oct = try container.decodeIfPresent(Int.self, forKey: .octave) ?? 0
            isDown = (oct < 0)
            isUp = (oct > 0)
        }
    }
    
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(stepIndex, forKey: .stepIndex)
        try container.encode(note, forKey: .note)
        try container.encode(gateFraction, forKey: .gateFraction)
        try container.encode(octave, forKey: .octave)
        try container.encode(isDown, forKey: .isDown)
        try container.encode(isUp, forKey: .isUp)
        try container.encode(isAccent, forKey: .isAccent)
        try container.encode(isSlide, forKey: .isSlide)
        try container.encode(isRest, forKey: .isRest)
    }
    
    /// Standard MIDI note number (Base C2 is 36, C3 is 48)
    public var midiNoteNumber: Int {
        let baseMidi = 36 // C2
        return baseMidi + note + (octave * 12)
    }
    
    /// Note name display string (e.g. "C", "D#", "G")
    public var noteName: String {
        let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B", "C'"]
        if note >= 0 && note < names.count {
            return names[note]
        }
        return "C"
    }
}

public enum SynthPatternMode: String, Codable { case pattern, free }

/// Each slot retains both its normal grid and its independently sized song timeline.
public struct TB303Pattern: Codable, Equatable {
    public static let stepCapacity = 64
    public var steps: [TB303Step]
    public var stepCount: Int {
        didSet {
            if (1...Self.stepCapacity).contains(oldValue), stepCount != oldValue {
                shiftSource = nil
                retainDuration(Double(oldValue) * stepDurationBeats)
            }
        }
    }
    public var isTriplet: Bool {
        didSet { if isTriplet != oldValue { shiftSource = nil; retainDuration(Double(stepCount) * (oldValue ? 1.0 / 6 : 1.0 / 4)) } }
    }
    public var mode: SynthPatternMode = .pattern {
        didSet {
            guard mode != oldValue else { return }; shiftSource = nil
            if oldValue == .free { retainDuration(freeLengthBeats ?? normalDurationBeats) }
            else { retainDuration(normalDurationBeats) }
        }
    }
    public var freeLengthBeats: Double? {
        didSet {
            let previous = oldValue ?? normalDurationBeats
            if (freeLengthBeats ?? normalDurationBeats) != previous { shiftSource = nil; retainDuration(previous) }
        }
    }
    /// Original content extent, retained when a length or mode change hides notes.
    /// Absent legacy metadata deliberately does not authorize out-of-range notes.
    public var retainedDurationBeats: Double?
    public var engineOverride: SynthEngineKind?
    /// nil uses the legacy step path; [] explicitly represents no authored notes.
    public var freeNotes: [SynthNoteEvent]? {
        didSet { shiftSource = nil }
    }
    public var shiftSource: SynthPatternShiftSource?
    public var stepDurationBeats: Double { isTriplet ? 1.0 / 6 : 1.0 / 4 }
    public var normalDurationBeats: Double { Double(stepCount) * stepDurationBeats }
    public var durationBeats: Double { mode == .free ? (freeLengthBeats ?? normalDurationBeats) : normalDurationBeats }
    public var storedDurationBeats: Double { max(durationBeats, max(freeLengthBeats ?? 0, retainedDurationBeats ?? 0)) }

    private mutating func retainDuration(_ duration: Double) {
        guard freeNotes != nil, duration.isFinite, duration > 0 else { return }
        retainedDurationBeats = max(retainedDurationBeats ?? 0, duration)
    }

    public init(steps: [TB303Step]? = nil, stepCount: Int = 16, isTriplet: Bool = false,
                engineOverride: SynthEngineKind? = nil, freeNotes: [SynthNoteEvent]? = nil,
                mode: SynthPatternMode = .pattern, freeLengthBeats: Double? = nil,
                retainedDurationBeats: Double? = nil) {
        if let steps {
            self.steps = Self.expandLegacySteps(steps)
        } else {
            self.steps = (0..<Self.stepCapacity).map { TB303Step(stepIndex: $0, isRest: $0 >= 16 || $0 % 2 != 0) }
        }
        self.stepCount = stepCount; self.isTriplet = isTriplet
        self.engineOverride = engineOverride; self.freeNotes = freeNotes
        self.mode = mode; self.freeLengthBeats = freeLengthBeats
        self.retainedDurationBeats = retainedDurationBeats
    }

    private static func expandLegacySteps(_ steps: [TB303Step]) -> [TB303Step] {
        guard steps.count == 16 else { return steps }
        return steps + (16..<stepCapacity).map { TB303Step(stepIndex: $0, isRest: true) }
    }

    private enum CodingKeys: String, CodingKey {
        case steps, stepCount, isTriplet, engineOverride, freeNotes, mode, freeLengthBeats, retainedDurationBeats, shiftSource
    }
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        steps = Self.expandLegacySteps(try container.decode([TB303Step].self, forKey: .steps))
        stepCount = try container.decodeIfPresent(Int.self, forKey: .stepCount) ?? 16
        isTriplet = try container.decodeIfPresent(Bool.self, forKey: .isTriplet) ?? false
        freeNotes = try container.decodeIfPresent([SynthNoteEvent].self, forKey: .freeNotes)
        mode = try container.decodeIfPresent(SynthPatternMode.self, forKey: .mode) ?? .pattern
        freeLengthBeats = try container.decodeIfPresent(Double.self, forKey: .freeLengthBeats)
        retainedDurationBeats = try container.decodeIfPresent(Double.self, forKey: .retainedDurationBeats)
        shiftSource = try container.decodeIfPresent(SynthPatternShiftSource.self, forKey: .shiftSource)
        if let raw = try container.decodeIfPresent(Int.self, forKey: .engineOverride) {
            guard let engine = SynthEngineKind(rawValue: raw) else {
                throw RackDocumentError.invalid("Unbekannte Pattern-Engine-ID \(raw).")
            }
            engineOverride = engine
        } else { engineOverride = nil }
    }

    public static func empty() -> TB303Pattern {
        TB303Pattern(steps: (0..<stepCapacity).map { TB303Step(stepIndex: $0, isRest: true) })
    }
}

/// Bank of 8 patterns (A, B, C, D)
public struct TB303Bank: Codable, Equatable {
    public var patterns: [TB303Pattern]
    
    public init() {
        self.patterns = (0..<8).map { _ in TB303Pattern() }
    }
}
