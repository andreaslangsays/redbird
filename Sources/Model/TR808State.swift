import Foundation
import Combine
import RedbirdCore

public final class TR808State: ObservableObject {
    // Sequencer Selection
    @Published public var selectedBank: Int = 0 { // 0=A, 1=B, 2=C, 3=D
        didSet {
            onPatternChanged?(currentPattern); onSelectionChanged?()
        }
    }
    @Published public var selectedPatternInBank: Int = 0 { // 0..7
        didSet {
            onPatternChanged?(currentPattern); onSelectionChanged?()
        }
    }
    @Published public var selectedInstrument: Int = 1 // default Bass Drum
    
    // 32 Patterns
    @Published public var patterns: [TR808Pattern] = (0..<32).map { _ in TR808Pattern() } {
        didSet {
            onPatternChanged?(currentPattern)
            if let changed = onPatternSlotsChanged {
                changed(patterns.indices.filter { !oldValue.indices.contains($0) || patterns[$0] != oldValue[$0] })
            }
        }
    }
    
    // Direct zero-latency callback to audio engine thread cache
    public var onSelectionChanged: (() -> Void)?
    public var onPatternSlotsChanged: (([Int]) -> Void)?
    public var onPatternChanged: ((TR808Pattern) -> Void)?
    
    // Shared Instrument Switches (false = main, true = alternate)
    @Published public var ltIsConga: Bool = false // LT / LC
    @Published public var mtIsConga: Bool = false // MT / MC
    @Published public var htIsConga: Bool = false // HT / HC
    @Published public var rsIsClaves: Bool = false // RS / CL
    @Published public var cpIsMaracas: Bool = false // CP / MA
    
    // Front Panel Knobs (normalized 0.0 to 1.0)
    @Published public var accentLevel: Float = 0.58
    
    @Published public var bdTone: Float = 0.88
    @Published public var bdDecay: Float = 0.55
    @Published public var bdLevel: Float = 0.85
    
    @Published public var sdTune: Float = 0.74
    @Published public var sdSnappy: Float = 0.55
    @Published public var sdLevel: Float = 0.80
    
    @Published public var ltTune: Float = 0.75
    @Published public var ltLevel: Float = 0.70
    
    @Published public var mtTune: Float = 0.75
    @Published public var mtLevel: Float = 0.70
    
    @Published public var htTune: Float = 0.75
    @Published public var htLevel: Float = 0.70
    
    @Published public var rsLevel: Float = 0.75
    @Published public var cpLevel: Float = 0.75
    @Published public var cbLevel: Float = 0.70
    
    @Published public var cyTone: Float = 0.70
    @Published public var cyDecay: Float = 0.55
    @Published public var cyLevel: Float = 0.70
    
    @Published public var ohDecay: Float = 0.65
    @Published public var ohLevel: Float = 0.75
    
    @Published public var chLevel: Float = 0.75
    
    // Mixer Strip
    @Published public var volume: Float = 0.80
    @Published public var pan: Float = 0.50
    @Published public var delaySend: Float = 0.0
    @Published public var isMixOn: Bool = true
    @Published public var distOn: Bool = false
    @Published public var pcfOn: Bool = false
    @Published public var compOn: Bool = false
    
    public init() {
        setupDefaultPattern()
    }
    
    public var activePatternIndex: Int {
        selectedBank * 8 + selectedPatternInBank
    }
    
    public var currentPattern: TR808Pattern {
        get {
            let idx = activePatternIndex
            guard idx < patterns.count else { return TR808Pattern() }
            return patterns[idx]
        }
        set {
            let idx = activePatternIndex
            if idx < patterns.count {
                patterns[idx] = newValue
            }
        }
    }
    
    public func toggleStepForSelectedInstrument(step: Int) {
        var pat = currentPattern
        pat.toggleStep(instrument: selectedInstrument, step: step)
        currentPattern = pat
    }
    
    public func setStepForSelectedInstrument(step: Int, on: Bool) {
        var pat = currentPattern
        pat.setStep(instrument: selectedInstrument, step: step, on: on)
        currentPattern = pat
    }
    
    public func clearCurrentPattern() {
        currentPattern = TR808Pattern.empty()
    }
    
    private func setupDefaultPattern() {
        var pat = TR808Pattern()
        // Default electro beat
        // BD on 0, 4, 8, 12, 14
        [0, 4, 8, 12, 14].forEach { pat.setStep(instrument: TR808Instrument.bassDrum.rawValue, step: $0, on: true) }
        // SD on 4, 12
        [4, 12].forEach { pat.setStep(instrument: TR808Instrument.snareDrum.rawValue, step: $0, on: true) }
        // CH on all even 16ths
        (0..<16).forEach { pat.setStep(instrument: TR808Instrument.closedHiHat.rawValue, step: $0, on: true) }
        // OH on 2, 6, 10, 14
        [2, 6, 10, 14].forEach { pat.setStep(instrument: TR808Instrument.openHiHat.rawValue, step: $0, on: true) }
        // AC on 0, 4, 8, 12
        [0, 4, 8, 12].forEach { pat.setStep(instrument: TR808Instrument.accent.rawValue, step: $0, on: true) }
        patterns[0] = pat
    }
}
