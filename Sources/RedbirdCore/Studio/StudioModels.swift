import Foundation

/// Top-level workspace mode: classic ReBirth 4-unit rack vs. flexible multi-track Studio DAW.
public enum WorkspaceMode: String, Codable, CaseIterable, Sendable {
    case classic
    case studio
}

/// Instrument category of a dynamic Studio track.
public enum StudioTrackKind: String, Codable, CaseIterable, Sendable {
    case synth
    case drums
}

/// Curated DAW track colors for visual grouping across sidebar, editor and track area.
public enum StudioTrackColor: String, Codable, CaseIterable, Identifiable, Sendable {
    case crimson
    case amber
    case gold
    case emerald
    case cyan
    case cobalt
    case violet
    case magenta

    public var id: String { rawValue }
}

/// Visual icon identity for each pad in the Unified Drum Machine and Drum Pattern Editor.
public enum DrumPadIcon: String, Codable, CaseIterable, Identifiable, Sendable {
    case kick
    case snare
    case rimshot
    case clap
    case lowTom
    case midTom
    case hiTom
    case closedHat
    case openHat
    case crash
    case ride
    case cowbell
    case conga
    case shaker
    case tambourine
    case perc

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .kick: return "Kick"
        case .snare: return "Snare"
        case .rimshot: return "Rimshot"
        case .clap: return "Clap"
        case .lowTom: return "Low Tom"
        case .midTom: return "Mid Tom"
        case .hiTom: return "Hi Tom"
        case .closedHat: return "Closed Hat"
        case .openHat: return "Open Hat"
        case .crash: return "Crash"
        case .ride: return "Ride"
        case .cowbell: return "Cowbell"
        case .conga: return "Conga"
        case .shaker: return "Shaker"
        case .tambourine: return "Tambourine"
        case .perc: return "Percussion"
        }
    }

    public var symbolName: String {
        switch self {
        case .kick: return "circle.inset.filled"
        case .snare: return "circle.grid.cross.fill"
        case .rimshot: return "line.diagonal"
        case .clap: return "hands.clap.fill"
        case .lowTom: return "oval.fill"
        case .midTom: return "oval.inset.filled"
        case .hiTom: return "oval"
        case .closedHat: return "minus.circle.fill"
        case .openHat: return "dot.circle.and.hand.point.up.left.fill"
        case .crash: return "sparkle"
        case .ride: return "sun.max.fill"
        case .cowbell: return "bell.fill"
        case .conga: return "cylinder.fill"
        case .shaker: return "aqi.medium"
        case .tambourine: return "record.circle"
        case .perc: return "waveform.circle.fill"
        }
    }
}

/// Per-pad filter mode in the Unified Drum Machine.
public enum DrumPadFilterMode: Int, Codable, CaseIterable, Identifiable, Sendable {
    case off = 0
    case lowpass = 1
    case highpass = 2
    case bandpass = 3

    public var id: Int { rawValue }

    public var shortTitle: String {
        switch self {
        case .off: return "OFF"
        case .lowpass: return "LP"
        case .highpass: return "HP"
        case .bandpass: return "BP"
        }
    }
}

/// Sound source assigned to a single pad in a Unified Drum Machine.
public enum DrumPadSource: Codable, Equatable, Sendable {
    /// Built-in factory sample ID (1000..1024 = 808, 1025..1045 = 909).
    case factorySample(Int)
    /// Sample from one of the 27 bundled vintage sound packs.
    case builtinPackSample(packID: String, sampleID: Int)
    /// Procedural 8-bit mu-law LinnDrum / LM-1 / Linn 9000 EPROM voice.
    /// `era`: 0=1980 LM-1, 1=1982 LinnDrum, 2=1984 Linn 9000; `socket`: 0..9; `chipID`: optional custom PROM chip.
    case linnPROM(era: Int, socket: Int, chipID: String?)
    /// Custom sample from a user `.redbirdkit` package.
    case userKitSample(kitID: String, sampleID: Int)
    /// Direct path to a user-imported audio file (WAV/AIFF/CAF).
    case audioFile(path: String)
}

/// Full sound-shaping configuration for one pad of the Unified Drum Machine.
public struct DrumPadConfig: Codable, Equatable, Identifiable, Sendable {
    public var id: Int
    public var name: String
    public var shortLabel: String
    public var icon: DrumPadIcon
    public var color: StudioTrackColor
    public var source: DrumPadSource
    public var level: Float
    public var pan: Float
    public var tuneSemitones: Float
    public var attack: Float
    public var decay: Float
    public var filterMode: DrumPadFilterMode
    public var filterCutoff: Float
    public var filterResonance: Float
    public var drive: Float
    public var snappy: Float
    /// How strongly an individual step Accent boosts this pad's gain, filter and punch (0..1).
    public var accentAmount: Float
    public var delaySend: Float
    /// 0 = no choke; 1..4 = mutually choking pad groups (e.g. Closed Hat & Open Hat in group 1).
    public var chokeGroup: Int
    public var muted: Bool
    public var soloed: Bool

    public init(
        id: Int,
        name: String,
        shortLabel: String,
        icon: DrumPadIcon,
        color: StudioTrackColor = .amber,
        source: DrumPadSource,
        level: Float = 0.82,
        pan: Float = 0.5,
        tuneSemitones: Float = 0,
        attack: Float = 0,
        decay: Float = 0.85,
        filterMode: DrumPadFilterMode = .lowpass,
        filterCutoff: Float = 1.0,
        filterResonance: Float = 0.0,
        drive: Float = 0.0,
        snappy: Float = 0.0,
        accentAmount: Float = 0.65,
        delaySend: Float = 0.0,
        chokeGroup: Int = 0,
        muted: Bool = false,
        soloed: Bool = false
    ) {
        self.id = id
        self.name = name
        self.shortLabel = shortLabel
        self.icon = icon
        self.color = color
        self.source = source
        self.level = level
        self.pan = pan
        self.tuneSemitones = tuneSemitones
        self.attack = attack
        self.decay = decay
        self.filterMode = filterMode
        self.filterCutoff = filterCutoff
        self.filterResonance = filterResonance
        self.drive = drive
        self.snappy = snappy
        self.accentAmount = accentAmount
        self.delaySend = delaySend
        self.chokeGroup = chokeGroup
        self.muted = muted
        self.soloed = soloed
    }

    public func validate() throws {
        guard (0..<16).contains(id) else {
            throw RackDocumentError.invalid("Ungültige Drum-Pad-ID.")
        }
        guard level.isFinite, (0...1).contains(level),
              pan.isFinite, (0...1).contains(pan),
              tuneSemitones.isFinite, (-24...24).contains(tuneSemitones),
              attack.isFinite, (0...1).contains(attack),
              decay.isFinite, (0...1).contains(decay),
              filterCutoff.isFinite, (0...1).contains(filterCutoff),
              filterResonance.isFinite, (0...1).contains(filterResonance),
              drive.isFinite, (0...1).contains(drive),
              snappy.isFinite, (0...1).contains(snappy),
              accentAmount.isFinite, (0...1).contains(accentAmount),
              delaySend.isFinite, (0...1).contains(delaySend),
              (0...4).contains(chokeGroup) else {
            throw RackDocumentError.invalid("Drum-Pad-Parameter außerhalb des gültigen Bereichs.")
        }
        if case let .linnPROM(era, socket, _) = source {
            guard (0...2).contains(era), (0..<10).contains(socket) else {
                throw RackDocumentError.invalid("Ungültige Linn-PROM-Quelle.")
            }
        }
    }
}

/// Complete kit configuration for a Studio Unified Drum Machine track (12..16 pads).
public struct UnifiedDrumKit: Codable, Equatable, Sendable {
    public static let maxPadCount = 16
    public static let defaultPadCount = 12

    public var name: String
    public var kitPresetID: String?
    public var pads: [DrumPadConfig]
    public var globalAccentDepth: Float
    public var flamTime: Float
    public var swing: Float

    public init(
        name: String,
        kitPresetID: String? = nil,
        pads: [DrumPadConfig],
        globalAccentDepth: Float = 0.65,
        flamTime: Float = 0.4,
        swing: Float = 0.0
    ) {
        self.name = name
        self.kitPresetID = kitPresetID
        self.pads = pads
        self.globalAccentDepth = globalAccentDepth
        self.flamTime = flamTime
        self.swing = swing
    }

    public func validate() throws {
        guard (1...Self.maxPadCount).contains(pads.count) else {
            throw RackDocumentError.invalid("Ungültige Anzahl Drum-Pads.")
        }
        guard globalAccentDepth.isFinite, (0...1).contains(globalAccentDepth),
              flamTime.isFinite, (0...1).contains(flamTime),
              swing.isFinite, (0...1).contains(swing) else {
            throw RackDocumentError.invalid("Ungültige globale Drum-Kit-Parameter.")
        }
        let ids = Set(pads.map(\.id))
        guard ids.count == pads.count else {
            throw RackDocumentError.invalid("Doppelte Drum-Pad-IDs im Kit.")
        }
        for pad in pads {
            try pad.validate()
        }
    }

    /// Authoritative ReBirth 338 factory sample label for resource IDs 1000..1045.
    public static func factorySampleName(for id: Int) -> String {
        let names808 = [
            "808 Kick", "808 Snare 1", "808 Snare 2", "808 Snare 3", "808 Snare 4", "808 Snare 5",
            "808 Snare Noise 1", "808 Snare Noise 2", "808 Snare Noise 3", "808 Snare Noise 4",
            "808 Cowbell", "808 Closed Hat", "808 Claves", "808 Clap", "808 Cymbal",
            "808 Hi Conga", "808 Hi Tom", "808 Low Conga", "808 Low Tom", "808 Maracas",
            "808 Mid Conga", "808 Mid Tom", "808 Open Hat", "808 Rimshot"
        ]
        let names909 = [
            "909 Kick 1", "909 Kick 2", "909 Kick 3", "909 Kick 4",
            "909 Snare 1", "909 Snare 2", "909 Snare 3", "909 Snare 4", "909 Snare 5",
            "909 Snare Noise 1", "909 Snare Noise 2", "909 Snare Noise 3",
            "909 Low Tom", "909 Mid Tom", "909 Hi Tom", "909 Rimshot", "909 Clap",
            "909 Closed Hat", "909 Open Hat", "909 Crash", "909 Ride"
        ]
        if (1000...1023).contains(id) {
            return names808[id - 1000]
        }
        if (1025...1045).contains(id) {
            return names909[id - 1025]
        }
        return "Werkssample #\(id)"
    }

    /// Starter kit built from classic TR-909 factory samples with modern per-pad controls.
    /// Resource IDs match `Vendor/OpenRB/orb-engine/src/samples.rs` (1000..1023 = 808, 1025..1045 = 909).
    public static func classic909() -> UnifiedDrumKit {
        UnifiedDrumKit(
            name: "Classic 909",
            kitPresetID: "factory.909",
            pads: [
                .init(id: 0, name: "Bass Drum", shortLabel: "BD", icon: .kick, color: .crimson, source: .factorySample(1025), level: 0.88, decay: 0.85, drive: 0.12),
                .init(id: 1, name: "Snare Drum", shortLabel: "SD", icon: .snare, color: .amber, source: .factorySample(1031), level: 0.86, decay: 0.82, snappy: 0.42),
                .init(id: 2, name: "Rimshot", shortLabel: "RS", icon: .rimshot, color: .gold, source: .factorySample(1040), level: 0.78, pan: 0.45),
                .init(id: 3, name: "Hand Clap", shortLabel: "CP", icon: .clap, color: .gold, source: .factorySample(1041), level: 0.80, pan: 0.55),
                .init(id: 4, name: "Low Tom", shortLabel: "LT", icon: .lowTom, color: .emerald, source: .factorySample(1037), level: 0.78, pan: 0.36),
                .init(id: 5, name: "Mid Tom", shortLabel: "MT", icon: .midTom, color: .emerald, source: .factorySample(1038), level: 0.78, pan: 0.50),
                .init(id: 6, name: "Hi Tom", shortLabel: "HT", icon: .hiTom, color: .emerald, source: .factorySample(1039), level: 0.78, pan: 0.64),
                .init(id: 7, name: "Closed Hat", shortLabel: "CH", icon: .closedHat, color: .cyan, source: .factorySample(1042), level: 0.78, pan: 0.56, decay: 0.48, chokeGroup: 1),
                .init(id: 8, name: "Open Hat", shortLabel: "OH", icon: .openHat, color: .cyan, source: .factorySample(1043), level: 0.76, pan: 0.56, decay: 0.72, chokeGroup: 1),
                .init(id: 9, name: "Crash", shortLabel: "CR", icon: .crash, color: .cobalt, source: .factorySample(1044), level: 0.74, pan: 0.34, decay: 0.92),
                .init(id: 10, name: "Ride", shortLabel: "RD", icon: .ride, color: .cobalt, source: .factorySample(1045), level: 0.74, pan: 0.66, decay: 0.90),
                .init(id: 11, name: "Cowbell", shortLabel: "CB", icon: .cowbell, color: .violet, source: .factorySample(1010), level: 0.82, pan: 0.42, decay: 0.86)
            ]
        )
    }

    /// Starter kit built from classic TR-808 factory samples with full per-pad shaping and individual accents.
    public static func classic808() -> UnifiedDrumKit {
        UnifiedDrumKit(
            name: "Classic 808",
            kitPresetID: "factory.808",
            pads: [
                .init(id: 0, name: "Bass Drum", shortLabel: "BD", icon: .kick, color: .crimson, source: .factorySample(1000), level: 0.90, decay: 0.88),
                .init(id: 1, name: "Snare Drum", shortLabel: "SD", icon: .snare, color: .amber, source: .factorySample(1003), level: 0.86, decay: 0.82, snappy: 0.48),
                .init(id: 2, name: "Rim / Clave", shortLabel: "RS", icon: .rimshot, color: .gold, source: .factorySample(1023), level: 0.78, pan: 0.46),
                .init(id: 3, name: "Hand Clap", shortLabel: "CP", icon: .clap, color: .gold, source: .factorySample(1013), level: 0.80, pan: 0.54),
                .init(id: 4, name: "Low Tom", shortLabel: "LT", icon: .lowTom, color: .emerald, source: .factorySample(1018), level: 0.78, pan: 0.35),
                .init(id: 5, name: "Mid Tom", shortLabel: "MT", icon: .midTom, color: .emerald, source: .factorySample(1021), level: 0.78, pan: 0.50),
                .init(id: 6, name: "Hi Tom", shortLabel: "HT", icon: .hiTom, color: .emerald, source: .factorySample(1016), level: 0.78, pan: 0.65),
                .init(id: 7, name: "Closed Hat", shortLabel: "CH", icon: .closedHat, color: .cyan, source: .factorySample(1011), level: 0.78, pan: 0.56, decay: 0.45, chokeGroup: 1),
                .init(id: 8, name: "Open Hat", shortLabel: "OH", icon: .openHat, color: .cyan, source: .factorySample(1022), level: 0.76, pan: 0.56, decay: 0.75, chokeGroup: 1),
                .init(id: 9, name: "Cymbal", shortLabel: "CY", icon: .crash, color: .cobalt, source: .factorySample(1014), level: 0.74, pan: 0.36, decay: 0.90),
                .init(id: 10, name: "Cowbell", shortLabel: "CB", icon: .cowbell, color: .violet, source: .factorySample(1010), level: 0.82, pan: 0.62, decay: 0.86),
                .init(id: 11, name: "Maracas", shortLabel: "MA", icon: .shaker, color: .magenta, source: .factorySample(1019), level: 0.74, pan: 0.44)
            ]
        )
    }

    /// LinnDrum / LM-1 / Linn 9000 EPROM starter kit.
    public static func linnDrum(era: Int = 1, name: String? = nil) -> UnifiedDrumKit {
        let clampedEra = max(0, min(2, era))
        let kitName = name ?? (clampedEra == 0 ? "Linn 1980 (LM-1)" : (clampedEra == 1 ? "Linn 1982 (LinnDrum)" : "Linn 1984 (Linn 9000)"))
        return UnifiedDrumKit(
            name: kitName,
            kitPresetID: "linn.era.\(clampedEra)",
            pads: [
                .init(id: 0, name: "Bass Drum", shortLabel: "BD", icon: .kick, color: .crimson, source: .linnPROM(era: clampedEra, socket: 0, chipID: nil), level: 0.90),
                .init(id: 1, name: "Snare Drum", shortLabel: "SD", icon: .snare, color: .amber, source: .linnPROM(era: clampedEra, socket: 1, chipID: nil), level: 0.86),
                .init(id: 2, name: "Sidestick", shortLabel: "RS", icon: .rimshot, color: .gold, source: .linnPROM(era: clampedEra, socket: 5, chipID: nil), level: 0.78, pan: 0.44),
                .init(id: 3, name: "Claps", shortLabel: "CP", icon: .clap, color: .gold, source: .linnPROM(era: clampedEra, socket: 6, chipID: nil), level: 0.80, pan: 0.56),
                .init(id: 4, name: "Low Tom", shortLabel: "LT", icon: .lowTom, color: .emerald, source: .linnPROM(era: clampedEra, socket: 2, chipID: nil), level: 0.78, pan: 0.35),
                .init(id: 5, name: "Mid Tom", shortLabel: "MT", icon: .midTom, color: .emerald, source: .linnPROM(era: clampedEra, socket: 3, chipID: nil), level: 0.78, pan: 0.50),
                .init(id: 6, name: "Hi Tom", shortLabel: "HT", icon: .hiTom, color: .emerald, source: .linnPROM(era: clampedEra, socket: 4, chipID: nil), level: 0.78, pan: 0.65),
                .init(id: 7, name: "Closed Hat", shortLabel: "CH", icon: .closedHat, color: .cyan, source: .linnPROM(era: clampedEra, socket: 7, chipID: nil), level: 0.78, pan: 0.58, decay: 0.28, chokeGroup: 1),
                .init(id: 8, name: "Open Hat", shortLabel: "OH", icon: .openHat, color: .cyan, source: .linnPROM(era: clampedEra, socket: 7, chipID: nil), level: 0.78, pan: 0.58, decay: 0.88, chokeGroup: 1),
                .init(id: 9, name: "Crash", shortLabel: "CR", icon: .crash, color: .cobalt, source: .linnPROM(era: clampedEra, socket: 8, chipID: nil), level: 0.74, pan: 0.34),
                .init(id: 10, name: "Ride", shortLabel: "RD", icon: .ride, color: .cobalt, source: .linnPROM(era: clampedEra, socket: 9, chipID: nil), level: 0.74, pan: 0.66),
                .init(id: 11, name: "Tambourine", shortLabel: "TB", icon: .tambourine, color: .violet, source: .linnPROM(era: clampedEra, socket: 6, chipID: "linn_tamb"), level: 0.72, pan: 0.40)
            ]
        )
    }

    /// Creates a UnifiedDrumKit backed by one of the 27 built-in vintage sample packs.
    public static func builtinPack(packID: String, name: String, prefer909Mapping: Bool = true) -> UnifiedDrumKit {
        var kit = prefer909Mapping ? classic909() : classic808()
        kit.name = name
        kit.kitPresetID = packID
        for index in kit.pads.indices {
            if case let .factorySample(sampleID) = kit.pads[index].source {
                kit.pads[index].source = .builtinPackSample(packID: packID, sampleID: sampleID)
            }
        }
        return kit
    }
}

/// Complete per-track synthesizer configuration, including per-track filter & character controls.
public struct SynthTrackConfig: Codable, Equatable, Sendable {
    public var engine: SynthEngineKind
    /// 0 = Sawtooth, 1 = Square (TB-303 waveform selector).
    public var waveform: Int
    public var tune: Float
    public var cutoff: Float
    public var resonance: Float
    public var envMod: Float
    public var decay: Float
    /// Accent depth on TB-303; output level on Modern engines.
    public var accent: Float
    // Extended Modern engine controls
    public var attack: Float
    public var sustain: Float
    public var release: Float
    public var shape: Float
    public var spread: Float
    public var motion: Float
    // Per-track filter & analog character controls (no longer shared globally)
    public var filterSlope: Int
    public var resonanceScale: Float
    public var waveSkew: Float
    public var analogDrift: Float
    public var filterAfterVCA: Bool
    public var lfoRate: Float
    public var octaveOffset: Int
    public var presetName: String?

    public init(
        engine: SynthEngineKind = .tb303,
        waveform: Int = 0,
        tune: Float = 0.5,
        cutoff: Float = 0.52,
        resonance: Float = 0.45,
        envMod: Float = 0.5,
        decay: Float = 0.55,
        accent: Float = 0.72,
        attack: Float = 0.01,
        sustain: Float = 0.75,
        release: Float = 0.22,
        shape: Float = 0.5,
        spread: Float = 0.35,
        motion: Float = 0.3,
        filterSlope: Int = 24,
        resonanceScale: Float = 1.0,
        waveSkew: Float = 0.0,
        analogDrift: Float = 0.0,
        filterAfterVCA: Bool = false,
        lfoRate: Float = 1.0,
        octaveOffset: Int = 0,
        presetName: String? = nil
    ) {
        self.engine = engine
        self.waveform = waveform
        self.tune = tune
        self.cutoff = cutoff
        self.resonance = resonance
        self.envMod = envMod
        self.decay = decay
        self.accent = accent
        self.attack = attack
        self.sustain = sustain
        self.release = release
        self.shape = shape
        self.spread = spread
        self.motion = motion
        self.filterSlope = filterSlope
        self.resonanceScale = resonanceScale
        self.waveSkew = waveSkew
        self.analogDrift = analogDrift
        self.filterAfterVCA = filterAfterVCA
        self.lfoRate = lfoRate
        self.octaveOffset = octaveOffset
        self.presetName = presetName
    }

    public func validate() throws {
        guard (0...1).contains(waveform),
              [tune, cutoff, resonance, envMod, decay, accent, attack, sustain, release, shape, spread, motion, analogDrift]
                .allSatisfy({ $0.isFinite && (0...1).contains($0) }),
              filterSlope == 12 || filterSlope == 24,
              resonanceScale.isFinite, (0...1.5).contains(resonanceScale),
              waveSkew.isFinite, (-1...1).contains(waveSkew),
              lfoRate.isFinite, (0.25...4).contains(lfoRate),
              (-3...3).contains(octaveOffset) else {
            throw RackDocumentError.invalid("Ungültige Synth-Spur-Parameter.")
        }
    }

    public static func starter(for engine: SynthEngineKind) -> SynthTrackConfig {
        switch engine {
        case .tb303:
            return SynthTrackConfig(engine: .tb303, waveform: 0, cutoff: 0.48, resonance: 0.62, envMod: 0.58, decay: 0.52, accent: 0.68)
        case .mini3:
            return SynthTrackConfig(engine: .mini3, cutoff: 0.58, resonance: 0.35, envMod: 0.45, decay: 0.55, accent: 0.80, attack: 0.01, sustain: 0.72, release: 0.24, shape: 0.35, spread: 0.38, motion: 0.42)
        case .junoDCO:
            return SynthTrackConfig(engine: .junoDCO, cutoff: 0.62, resonance: 0.28, envMod: 0.40, decay: 0.60, accent: 0.80, attack: 0.02, sustain: 0.78, release: 0.32, shape: 0.45, spread: 0.35, motion: 0.52)
        case .supersaw:
            return SynthTrackConfig(engine: .supersaw, cutoff: 0.68, resonance: 0.22, envMod: 0.38, decay: 0.58, accent: 0.80, attack: 0.02, sustain: 0.80, release: 0.28, shape: 0.55, spread: 0.52, motion: 0.65)
        case .fm2:
            return SynthTrackConfig(engine: .fm2, cutoff: 0.72, resonance: 0.20, envMod: 0.48, decay: 0.48, accent: 0.80, attack: 0.005, sustain: 0.55, release: 0.25, shape: 0.25, spread: 0.42, motion: 0.28)
        case .wavetable:
            return SynthTrackConfig(engine: .wavetable, cutoff: 0.65, resonance: 0.30, envMod: 0.42, decay: 0.58, accent: 0.80, attack: 0.02, sustain: 0.76, release: 0.30, shape: 0.40, spread: 0.30, motion: 0.48)
        }
    }
}

/// Discriminated instrument payload attached to a Studio track.
public enum StudioInstrumentConfig: Codable, Equatable, Sendable {
    case synth(SynthTrackConfig)
    case drums(UnifiedDrumKit)

    public var kind: StudioTrackKind {
        switch self {
        case .synth: return .synth
        case .drums: return .drums
        }
    }

    public func validate() throws {
        switch self {
        case let .synth(config): try config.validate()
        case let .drums(kit): try kit.validate()
        }
    }
}

/// Per-track mixer and insert-effect routing state.
public struct StudioTrackMixer: Codable, Equatable, Sendable {
    public var volume: Float
    public var pan: Float
    public var muted: Bool
    public var soloed: Bool
    public var recordArmed: Bool
    public var delaySend: Float
    public var distOn: Bool
    public var distAmount: Float
    public var pcfOn: Bool
    public var pcfAmount: Float
    public var compOn: Bool
    public var compAmount: Float

    public init(
        volume: Float = 0.80,
        pan: Float = 0.5,
        muted: Bool = false,
        soloed: Bool = false,
        recordArmed: Bool = false,
        delaySend: Float = 0.0,
        distOn: Bool = false,
        distAmount: Float = 1.0,
        pcfOn: Bool = false,
        pcfAmount: Float = 1.0,
        compOn: Bool = false,
        compAmount: Float = 1.0
    ) {
        self.volume = volume
        self.pan = pan
        self.muted = muted
        self.soloed = soloed
        self.recordArmed = recordArmed
        self.delaySend = delaySend
        self.distOn = distOn
        self.distAmount = distAmount
        self.pcfOn = pcfOn
        self.pcfAmount = pcfAmount
        self.compOn = compOn
        self.compAmount = compAmount
    }

    public func validate() throws {
        guard [volume, pan, delaySend, distAmount, pcfAmount, compAmount].allSatisfy({ $0.isFinite && (0...1).contains($0) }) else {
            throw RackDocumentError.invalid("Ungültige Spur-Mixer-Parameter.")
        }
    }
}
