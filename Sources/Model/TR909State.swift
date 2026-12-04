import Foundation
import Combine
import RedbirdCore

public final class TR909State: ObservableObject {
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
    @Published public var flamButtonActive: Bool = false // when on, step clicks program flams
    
    // 32 Patterns
    @Published public var patterns: [TR909Pattern] = (0..<32).map { _ in TR909Pattern() } {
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
    public var onPatternChanged: ((TR909Pattern) -> Void)?
    
    // Front Panel Knobs (normalized 0.0 to 1.0)
    @Published public var accentLevel: Float = 0.58
    @Published public var flamTime: Float = 0.40
    
    @Published public var bdtune: Float = 0.50
    @Published public var bdAttack: Float = 0.65
    @Published public var bdDecay: Float = 0.55
    @Published public var bdLevel: Float = 0.85
    
    @Published public var sdTune: Float = 0.50
    @Published public var sdTone: Float = 0.55
    @Published public var sdSnappy: Float = 0.65
    @Published public var sdLevel: Float = 0.80
    
    @Published public var ltTune: Float = 0.50
    @Published public var ltDecay: Float = 0.50
    @Published public var ltLevel: Float = 0.70
    
    @Published public var mtTune: Float = 0.50
    @Published public var mtDecay: Float = 0.50
    @Published public var mtLevel: Float = 0.70
    
    @Published public var htTune: Float = 0.50
    @Published public var htDecay: Float = 0.50
    @Published public var htLevel: Float = 0.70
    
    @Published public var rsLevel: Float = 0.75
    @Published public var cpLevel: Float = 0.75
    
    @Published public var chDecay: Float = 0.50
    @Published public var ohDecay: Float = 0.65
    @Published public var hhLevel: Float = 0.75 // shared CH/OH level
    
    @Published public var ccTune: Float = 0.50
    @Published public var ccLevel: Float = 0.75
    
    @Published public var rcTune: Float = 0.50
    @Published public var rcLevel: Float = 0.75

    // Drum 2 Engine & LinnDrum (LM-1 / LinnDrum / Linn 9000) Voice State
    @Published public var engineKind: Drum909EngineKind = .tr909
    @Published public var linnPans: [Float] = Array(repeating: 0.5, count: LinnDrumSocket.allCases.count)
    @Published public var linnExtraTunes: [Float] = Array(repeating: 0.5, count: 3)
    @Published public var linnChipIDs: [String?] = Array(repeating: nil, count: LinnDrumSocket.allCases.count)
    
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
    
    public var currentPattern: TR909Pattern {
        get {
            let idx = activePatternIndex
            guard idx < patterns.count else { return TR909Pattern() }
            return patterns[idx]
        }
        set {
            let idx = activePatternIndex
            if idx < patterns.count {
                patterns[idx] = newValue
            }
        }
    }
    
    /// Handles step clicks. Redbird Manual p. 30, 31:
    /// - Normal click: cycles Off -> Low (1) -> High (2) -> Off (or Flam 3 if flam button active)
    /// - Command-click: Sets step directly to Low volume (1)
    /// - Option-click: Sets step directly to High volume (2)
    /// - Command-Option-click: Sets step directly to Flam (3)
    /// Clicking a step that is already in that state turns it Off (0).
    public func handleStepClick(step: Int, commandKey: Bool = false, optionKey: Bool = false) {
        var pat = currentPattern
        if commandKey && optionKey {
            pat.setStepDirect(instrument: selectedInstrument, step: step, targetValue: 3)
        } else if optionKey {
            pat.setStepDirect(instrument: selectedInstrument, step: step, targetValue: 2)
        } else if commandKey {
            pat.setStepDirect(instrument: selectedInstrument, step: step, targetValue: 1)
        } else {
            pat.cycleStep(instrument: selectedInstrument, step: step, flamMode: flamButtonActive)
        }
        currentPattern = pat
    }
    
    public func setStepForSelectedInstrument(step: Int, value: UInt8) {
        var pat = currentPattern
        pat.setStep(instrument: selectedInstrument, step: step, value: value)
        currentPattern = pat
    }
    
    public func clearCurrentPattern() {
        currentPattern = TR909Pattern.empty()
    }

    public var linnDrumPatch: LinnDrumPatch {
        get {
            LinnDrumPatch(engine: engineKind, pans: linnPans, extraTunes: linnExtraTunes, chipIDs: linnChipIDs)
        }
        set {
            LinnDrumCatalog.preburnPatch(newValue)
            if engineKind != newValue.engine { engineKind = newValue.engine }
            if linnPans != newValue.pans { linnPans = newValue.pans }
            if linnExtraTunes != newValue.extraTunes { linnExtraTunes = newValue.extraTunes }
            if linnChipIDs != newValue.chipIDs { linnChipIDs = newValue.chipIDs }
        }
    }

    public func setLinnEngine(_ kind: Drum909EngineKind) {
        if kind.isLinn {
            var preview = linnDrumPatch
            preview.engine = kind
            LinnDrumCatalog.preburnPatch(preview)
        }
        engineKind = kind
    }

    public func setLinnChip(_ chipID: String?, socket: LinnDrumSocket) {
        guard socket.rawValue < linnChipIDs.count else { return }
        if engineKind.isLinn {
            LinnDrumCatalog.preburnChip(era: engineKind.eraIndex, socket: socket, chipID: chipID)
        }
        if linnChipIDs[socket.rawValue] != chipID {
            linnChipIDs[socket.rawValue] = chipID
        }
    }

    public func applyLinnKit(_ kitIndex: Int?) {
        if let kitIndex {
            LinnDrumCatalog.preburnKit(era: engineKind.eraIndex, kitIndex: kitIndex)
            linnChipIDs = LinnDrumCatalog.kitChipIDs(kitIndex: kitIndex)
        } else {
            linnChipIDs = Array(repeating: nil, count: LinnDrumSocket.allCases.count)
        }
    }

    public func applyLinnPercussionSet() {
        let ids = LinnDrumCatalog.percussionSetChipIDs(era: engineKind.eraIndex)
        for socket in LinnDrumSocket.allCases {
            LinnDrumCatalog.preburnChip(era: engineKind.eraIndex, socket: socket, chipID: ids[socket.rawValue])
        }
        linnChipIDs = ids
    }

    public func resetLinnPansAndExtraTunes() {
        linnPans = Array(repeating: 0.5, count: LinnDrumSocket.allCases.count)
        linnExtraTunes = Array(repeating: 0.5, count: 3)
    }

    public var activeLinnKitTitle: String {
        guard engineKind.isLinn else { return "" }
        if linnChipIDs.allSatisfy({ $0 == nil }) { return "Werk-EPROMs" }
        if LinnDrumCatalog.isPercussionSet(linnChipIDs, era: engineKind.eraIndex) { return "Percussion-Set" }
        if let kitIdx = LinnDrumCatalog.kitIndex(matching: linnChipIDs),
           kitIdx < LinnDrumCatalog.kits.count {
            return LinnDrumCatalog.kits[kitIdx].tag
        }
        return "Custom EPROMs"
    }

    public func channelDisplayLabel(for instrument: Int) -> String {
        guard engineKind.isLinn else {
            return TR909Instrument(rawValue: instrument)?.label ?? ""
        }
        return LinnDrumCatalog.shortChannelLabel(for: instrument, era: engineKind.eraIndex, chipIDs: linnChipIDs)
    }
    
    private func setupDefaultPattern() {
        var pat = TR909Pattern()
        // Classic 909 four-on-the-floor
        // BD on 0, 4, 8, 12 (accent hits = 2)
        [0, 4, 8, 12].forEach { pat.setStep(instrument: TR909Instrument.bassDrum.rawValue, step: $0, value: 2) }
        // Clap on 4, 12 (accent hits)
        [4, 12].forEach { pat.setStep(instrument: TR909Instrument.clap.rawValue, step: $0, value: 2) }
        // CH on all steps
        (0..<16).forEach { pat.setStep(instrument: TR909Instrument.closedHiHat.rawValue, step: $0, value: 1) }
        // OH on 2, 6, 10, 14
        [2, 6, 10, 14].forEach { pat.setStep(instrument: TR909Instrument.openHiHat.rawValue, step: $0, value: 2) }
        // Total accent on 0, 4, 8, 12
        [0, 4, 8, 12].forEach { pat.setStep(instrument: TR909Instrument.accent.rawValue, step: $0, value: 2) }
        patterns[0] = pat
    }
}
