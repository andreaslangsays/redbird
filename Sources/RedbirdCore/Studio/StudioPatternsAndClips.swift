import Foundation

/// Single step cell for one pad in a Studio Drum Pattern.
/// Unlike the classic TR-808 shared accent row, every pad & step owns its own
/// independent velocity, accent flag, flam and substep ratchet.
public struct DrumStepCell: Codable, Equatable, Sendable {
    public var active: Bool
    /// MIDI-style velocity 1...127.
    public var velocity: UInt8
    /// Per-pad, per-step individual accent boost.
    public var accent: Bool
    /// Triggers a delayed double-strike (flam).
    public var flam: Bool
    /// Substep ratchet count (1 = normal hit, 2..4 = roll/ratchet).
    public var substeps: UInt8

    public init(
        active: Bool = false,
        velocity: UInt8 = 100,
        accent: Bool = false,
        flam: Bool = false,
        substeps: UInt8 = 1
    ) {
        self.active = active
        self.velocity = max(1, min(127, velocity))
        self.accent = accent
        self.flam = flam
        self.substeps = max(1, min(4, substeps))
    }

    public static let off = DrumStepCell(active: false, velocity: 100, accent: false, flam: false, substeps: 1)

    public static func hit(velocity: UInt8 = 100, accent: Bool = false, flam: Bool = false, substeps: UInt8 = 1) -> DrumStepCell {
        DrumStepCell(active: true, velocity: velocity, accent: accent, flam: flam, substeps: substeps)
    }

    public func validate() throws {
        guard (1...127).contains(velocity), (1...4).contains(substeps) else {
            throw RackDocumentError.invalid("Ungültige Drum-Step-Zelle.")
        }
    }
}

/// Bank-free drum pattern payload used by Pattern Regions in the Studio Track Area.
public struct DrumPatternData: Codable, Equatable, Identifiable, Sendable {
    public static let padCapacity = UnifiedDrumKit.maxPadCount // 16
    public static let stepCapacity = 64

    public var id: UUID
    public var name: String
    public var stepCount: Int
    public var isTriplet: Bool
    /// 16 pads x 64 retained step cells (resizing stepCount preserves hidden steps).
    public var padSteps: [[DrumStepCell]]

    public init(
        id: UUID = UUID(),
        name: String = "Drum Pattern",
        stepCount: Int = 16,
        isTriplet: Bool = false,
        padSteps: [[DrumStepCell]]? = nil
    ) {
        self.id = id
        self.name = name
        self.stepCount = max(1, min(Self.stepCapacity, stepCount))
        self.isTriplet = isTriplet
        if let padSteps {
            self.padSteps = Self.normalizedGrid(padSteps)
        } else {
            self.padSteps = Array(
                repeating: Array(repeating: .off, count: Self.stepCapacity),
                count: Self.padCapacity
            )
        }
    }

    public var stepDurationBeats: Double {
        isTriplet ? (1.0 / 6.0) : 0.25
    }

    public var durationBeats: Double {
        Double(stepCount) * stepDurationBeats
    }

    public func cell(pad: Int, step: Int) -> DrumStepCell {
        guard (0..<Self.padCapacity).contains(pad), (0..<Self.stepCapacity).contains(step) else {
            return .off
        }
        return padSteps[pad][step]
    }

    public mutating func setCell(pad: Int, step: Int, _ cell: DrumStepCell) {
        guard (0..<Self.padCapacity).contains(pad), (0..<Self.stepCapacity).contains(step) else { return }
        padSteps[pad][step] = cell
    }

    public mutating func toggleStep(pad: Int, step: Int, accent: Bool = false, velocity: UInt8 = 100, flam: Bool = false) {
        guard (0..<Self.padCapacity).contains(pad), (0..<Self.stepCapacity).contains(step) else { return }
        let current = padSteps[pad][step]
        if current.active && current.accent == accent && current.flam == flam {
            padSteps[pad][step].active = false
        } else {
            padSteps[pad][step] = .hit(velocity: velocity, accent: accent, flam: flam)
        }
    }

    public mutating func toggleAccent(pad: Int, step: Int) {
        guard (0..<Self.padCapacity).contains(pad), (0..<Self.stepCapacity).contains(step) else { return }
        if !padSteps[pad][step].active {
            padSteps[pad][step] = .hit(velocity: 118, accent: true)
        } else {
            padSteps[pad][step].accent.toggle()
        }
    }

    public mutating func clear() {
        padSteps = Array(repeating: Array(repeating: .off, count: Self.stepCapacity), count: Self.padCapacity)
    }

    public mutating func shift(by delta: Int) {
        let len = max(1, min(Self.stepCapacity, stepCount))
        let offset = ((delta % len) + len) % len
        guard offset != 0 else { return }
        for pad in 0..<Self.padCapacity {
            let activeSlice = Array(padSteps[pad][0..<len])
            for step in 0..<len {
                let source = (step - offset + len) % len
                padSteps[pad][step] = activeSlice[source]
            }
        }
    }

    public func validate() throws {
        guard (1...Self.stepCapacity).contains(stepCount),
              padSteps.count == Self.padCapacity,
              padSteps.allSatisfy({ $0.count == Self.stepCapacity }) else {
            throw RackDocumentError.invalid("Ungültige Drum-Pattern-Dimensionen.")
        }
        for row in padSteps {
            for cell in row {
                try cell.validate()
            }
        }
    }

    private static func normalizedGrid(_ input: [[DrumStepCell]]) -> [[DrumStepCell]] {
        var result = Array(
            repeating: Array(repeating: DrumStepCell.off, count: stepCapacity),
            count: padCapacity
        )
        for p in 0..<min(padCapacity, input.count) {
            for s in 0..<min(stepCapacity, input[p].count) {
                result[p][s] = input[p][s]
            }
        }
        return result
    }

    /// Clean starter groove demonstrating per-pad individual accents (only specific hits accented).
    public static func starterGroove() -> DrumPatternData {
        var p = DrumPatternData(name: "Main Groove", stepCount: 16)
        // Kick: 4-on-the-floor with accented downbeat
        for step in [0, 4, 8, 12] {
            p.setCell(pad: 0, step: step, .hit(velocity: step == 0 ? 120 : 104, accent: step == 0))
        }
        // Snare on 5 & 13 with accented beat 4
        p.setCell(pad: 1, step: 4, .hit(velocity: 102, accent: false))
        p.setCell(pad: 1, step: 12, .hit(velocity: 118, accent: true))
        // Clap layered softly on 12
        p.setCell(pad: 3, step: 12, .hit(velocity: 92, accent: false))
        // Closed Hi-Hat 8ths with accented offbeats
        for step in stride(from: 0, to: 16, by: 2) {
            let offbeat = (step % 4 == 2)
            p.setCell(pad: 7, step: step, .hit(velocity: offbeat ? 110 : 76, accent: offbeat))
        }
        // Open Hi-Hat on step 14 (choked by next CH)
        p.setCell(pad: 8, step: 14, .hit(velocity: 100, accent: false))
        return p
    }
}

/// Bank-free step pattern payload for synth Pattern Regions (e.g. 303-style step sequencing).
public struct SynthStepPatternData: Codable, Equatable, Identifiable {
    public static let stepCapacity = 64

    public var id: UUID
    public var name: String
    public var stepCount: Int
    public var isTriplet: Bool
    public var steps: [TB303Step]

    public init(
        id: UUID = UUID(),
        name: String = "Synth Pattern",
        stepCount: Int = 16,
        isTriplet: Bool = false,
        steps: [TB303Step]? = nil
    ) {
        self.id = id
        self.name = name
        self.stepCount = max(1, min(Self.stepCapacity, stepCount))
        self.isTriplet = isTriplet
        if let steps {
            var padded = Array(steps.prefix(Self.stepCapacity))
            while padded.count < Self.stepCapacity {
                padded.append(TB303Step(stepIndex: padded.count, isRest: true))
            }
            self.steps = padded
        } else {
            self.steps = (0..<Self.stepCapacity).map { TB303Step(stepIndex: $0, isRest: true) }
        }
    }

    public var stepDurationBeats: Double {
        isTriplet ? (1.0 / 6.0) : 0.25
    }

    public var durationBeats: Double {
        Double(stepCount) * stepDurationBeats
    }

    public func validate() throws {
        guard (1...Self.stepCapacity).contains(stepCount), steps.count == Self.stepCapacity else {
            throw RackDocumentError.invalid("Ungültiges Synth-Step-Pattern.")
        }
        for step in steps {
            guard (0...12).contains(step.note), step.gateFraction.isFinite, step.gateFraction > 0, step.gateFraction <= 1 else {
                throw RackDocumentError.invalid("Ungültiger Synth-Step.")
            }
        }
    }
}

/// Free polyphonic MIDI region payload of arbitrary length for DAW-style synth recording and editing.
public struct MIDIRegionData: Codable, Equatable {
    public static let maxLengthBeats: Double = 4096.0
    public static let maxNoteCount = 16_384

    public var notes: [SynthNoteEvent]
    public var lengthBeats: Double

    public init(notes: [SynthNoteEvent] = [], lengthBeats: Double = 4.0) {
        self.notes = notes
        self.lengthBeats = max(0.25, min(Self.maxLengthBeats, lengthBeats))
    }

    public func validate() throws {
        guard lengthBeats.isFinite, lengthBeats > 0, lengthBeats <= Self.maxLengthBeats else {
            throw RackDocumentError.invalid("Ungültige MIDI-Region-Länge.")
        }
        guard notes.count <= Self.maxNoteCount else {
            throw RackDocumentError.invalid("Zu viele Noten in MIDI-Region.")
        }
        var ids = Set<UInt32>()
        for note in notes {
            guard note.id != 0, ids.insert(note.id).inserted,
                  note.midiNote <= 127,
                  note.startBeat.isFinite, note.startBeat >= 0, note.startBeat < lengthBeats,
                  note.durationBeats.isFinite, note.durationBeats > 0,
                  note.startBeat + note.durationBeats <= Self.maxLengthBeats,
                  note.velocity.isFinite, note.velocity > 0, note.velocity <= 1 else {
                throw RackDocumentError.invalid("Ungültige Note in MIDI-Region.")
            }
        }
    }

    /// Starter bassline MIDI region (1 bar in C minor).
    public static func starterBassline() -> MIDIRegionData {
        MIDIRegionData(
            notes: [
                SynthNoteEvent(id: 1, midiNote: 36, startBeat: 0.0, durationBeats: 0.45, velocity: 0.92, isAccent: true),
                SynthNoteEvent(id: 2, midiNote: 36, startBeat: 0.75, durationBeats: 0.22, velocity: 0.78),
                SynthNoteEvent(id: 3, midiNote: 39, startBeat: 1.0, durationBeats: 0.40, velocity: 0.85),
                SynthNoteEvent(id: 4, midiNote: 43, startBeat: 1.75, durationBeats: 0.22, velocity: 0.88, isAccent: true),
                SynthNoteEvent(id: 5, midiNote: 36, startBeat: 2.0, durationBeats: 0.45, velocity: 0.84),
                SynthNoteEvent(id: 6, midiNote: 46, startBeat: 2.75, durationBeats: 0.45, velocity: 0.92, isAccent: true),
                SynthNoteEvent(id: 7, midiNote: 43, startBeat: 3.5, durationBeats: 0.40, velocity: 0.80)
            ],
            lengthBeats: 4.0
        )
    }
}

/// Content carried by a TrackClip on the Studio arrangement timeline.
public enum TrackClipPayload: Codable, Equatable {
    /// References a bank-free DrumPatternData in `StudioProjectDocument.drumPatterns` (supports Alias & Unique Copy).
    case drumPattern(patternID: UUID)
    /// References a bank-free SynthStepPatternData in `StudioProjectDocument.synthStepPatterns`.
    case synthStepPattern(patternID: UUID)
    /// Inline free polyphonic MIDI region (for free recording and full DAW piano roll editing).
    case midi(MIDIRegionData)
}

/// A movable, resizable, loopable region on a Studio track (Logic Pro / Studio One style).
public struct TrackClip: Codable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var startBeat: Double
    /// Visible duration on the timeline; when `loopEnabled` and `durationBeats > contentLength`, it loops.
    public var durationBeats: Double
    /// Offset into the underlying pattern/MIDI content when left-trimmed.
    public var contentOffsetBeats: Double
    public var loopEnabled: Bool
    public var color: StudioTrackColor?
    public var payload: TrackClipPayload

    public init(
        id: UUID = UUID(),
        name: String,
        startBeat: Double,
        durationBeats: Double,
        contentOffsetBeats: Double = 0,
        loopEnabled: Bool = true,
        color: StudioTrackColor? = nil,
        payload: TrackClipPayload
    ) {
        self.id = id
        self.name = name
        self.startBeat = startBeat
        self.durationBeats = durationBeats
        self.contentOffsetBeats = contentOffsetBeats
        self.loopEnabled = loopEnabled
        self.color = color
        self.payload = payload
    }

    public var endBeat: Double { startBeat + durationBeats }
}

/// A single dynamically-added instrument track in Redbird Studio Mode.
public struct StudioTrack: Codable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var color: StudioTrackColor
    public var instrument: StudioInstrumentConfig
    public var mixer: StudioTrackMixer
    public var clips: [TrackClip]
    /// UI-persisted active pad index for drum tracks (0..15).
    public var selectedPadIndex: Int

    public init(
        id: UUID = UUID(),
        name: String,
        color: StudioTrackColor = .amber,
        instrument: StudioInstrumentConfig,
        mixer: StudioTrackMixer = StudioTrackMixer(),
        clips: [TrackClip] = [],
        selectedPadIndex: Int = 0
    ) {
        self.id = id
        self.name = name
        self.color = color
        self.instrument = instrument
        self.mixer = mixer
        self.clips = clips
        self.selectedPadIndex = selectedPadIndex
    }

    public var kind: StudioTrackKind { instrument.kind }
}

/// Shared master effects bus configuration for Studio Mode.
public struct StudioMasterFX: Codable, Equatable {
    public var masterVolume: Float = 0.82
    public var masterDistOn: Bool = true
    public var masterPcfOn: Bool = true
    public var masterCompOn: Bool = false
    public var peakProtection: Float = 0.5
    // PCF
    public var pcfEnabled: Bool = false
    public var pcfPattern: Int = 0
    public var pcfIsBP: Bool = false
    public var pcfFreq: Float = 0.5
    public var pcfQ: Float = 0.5
    public var pcfAmt: Float = 0.5
    public var pcfDec: Float = 0.5
    public var pcfConfiguration: PCFConfiguration = PCFConfiguration()
    // Distortion
    public var distEnabled: Bool = false
    public var distAmount: Float = 0.5
    public var distShape: Float = 0.5
    // Delay
    public var delayEnabled: Bool = false
    public var delaySteps: Int = 3
    public var delayIsTriplet: Bool = false
    public var delayFeedback: Float = 0.4
    public var delayPan: Float = 0.5
    // Compressor
    public var compEnabled: Bool = false
    public var compRatio: Float = 0.5
    public var compThreshold: Float = 0.5

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        masterVolume = try c.decodeIfPresent(Float.self, forKey: .masterVolume) ?? 0.82
        masterDistOn = try c.decodeIfPresent(Bool.self, forKey: .masterDistOn) ?? true
        masterPcfOn = try c.decodeIfPresent(Bool.self, forKey: .masterPcfOn) ?? true
        masterCompOn = try c.decodeIfPresent(Bool.self, forKey: .masterCompOn) ?? false
        peakProtection = try c.decodeIfPresent(Float.self, forKey: .peakProtection) ?? 0.5
        pcfEnabled = try c.decodeIfPresent(Bool.self, forKey: .pcfEnabled) ?? false
        pcfPattern = try c.decodeIfPresent(Int.self, forKey: .pcfPattern) ?? 0
        pcfIsBP = try c.decodeIfPresent(Bool.self, forKey: .pcfIsBP) ?? false
        pcfFreq = try c.decodeIfPresent(Float.self, forKey: .pcfFreq) ?? 0.5
        pcfQ = try c.decodeIfPresent(Float.self, forKey: .pcfQ) ?? 0.5
        pcfAmt = try c.decodeIfPresent(Float.self, forKey: .pcfAmt) ?? 0.5
        pcfDec = try c.decodeIfPresent(Float.self, forKey: .pcfDec) ?? 0.5
        pcfConfiguration = try c.decodeIfPresent(PCFConfiguration.self, forKey: .pcfConfiguration) ?? PCFConfiguration()
        distEnabled = try c.decodeIfPresent(Bool.self, forKey: .distEnabled) ?? false
        distAmount = try c.decodeIfPresent(Float.self, forKey: .distAmount) ?? 0.5
        distShape = try c.decodeIfPresent(Float.self, forKey: .distShape) ?? 0.5
        delayEnabled = try c.decodeIfPresent(Bool.self, forKey: .delayEnabled) ?? false
        delaySteps = try c.decodeIfPresent(Int.self, forKey: .delaySteps) ?? 3
        delayIsTriplet = try c.decodeIfPresent(Bool.self, forKey: .delayIsTriplet) ?? false
        delayFeedback = try c.decodeIfPresent(Float.self, forKey: .delayFeedback) ?? 0.4
        delayPan = try c.decodeIfPresent(Float.self, forKey: .delayPan) ?? 0.5
        compEnabled = try c.decodeIfPresent(Bool.self, forKey: .compEnabled) ?? false
        compRatio = try c.decodeIfPresent(Float.self, forKey: .compRatio) ?? 0.5
        compThreshold = try c.decodeIfPresent(Float.self, forKey: .compThreshold) ?? 0.5
    }

    public func validate() throws {
        guard [masterVolume, peakProtection, pcfFreq, pcfQ, pcfAmt, pcfDec, distAmount, distShape, delayFeedback, delayPan, compRatio, compThreshold]
            .allSatisfy({ $0.isFinite && (0...1).contains($0) }),
              (0..<55).contains(pcfPattern),
              (1...16).contains(delaySteps),
              pcfConfiguration.isValid else {
            throw RackDocumentError.invalid("Ungültige Master-FX-Konfiguration.")
        }
    }
}

/// Top-level document format for Redbird Studio Mode (flexible multi-track, bank-free).
public struct StudioProjectDocument: Codable, Equatable {
    public static let formatIdentifier = "Redbird.studio"
    public static let currentVersion = 1
    public static let maxTrackCount = 32
    public static let maxTimelineBeats: Double = 65_536.0

    public var format: String = StudioProjectDocument.formatIdentifier
    public var version: Int = StudioProjectDocument.currentVersion
    public var title: String
    public var tempo: Double
    public var shuffle: Float
    public var beatsPerBar: Int
    public var cycleEnabled: Bool
    public var cycleStartBeat: Double
    public var cycleEndBeat: Double
    public var metronomeEnabled: Bool
    public var tracks: [StudioTrack]
    public var drumPatterns: [UUID: DrumPatternData]
    public var synthStepPatterns: [UUID: SynthStepPatternData]
    public var masterFX: StudioMasterFX
    public var selectedTrackID: UUID?

    public init(
        title: String = "Untitled Studio Project",
        tempo: Double = 124.0,
        shuffle: Float = 0.0,
        beatsPerBar: Int = 4,
        cycleEnabled: Bool = true,
        cycleStartBeat: Double = 0.0,
        cycleEndBeat: Double = 16.0,
        metronomeEnabled: Bool = false,
        tracks: [StudioTrack] = [],
        drumPatterns: [UUID: DrumPatternData] = [:],
        synthStepPatterns: [UUID: SynthStepPatternData] = [:],
        masterFX: StudioMasterFX = StudioMasterFX(),
        selectedTrackID: UUID? = nil
    ) {
        self.title = title
        self.tempo = tempo
        self.shuffle = shuffle
        self.beatsPerBar = beatsPerBar
        self.cycleEnabled = cycleEnabled
        self.cycleStartBeat = cycleStartBeat
        self.cycleEndBeat = cycleEndBeat
        self.metronomeEnabled = metronomeEnabled
        self.tracks = tracks
        self.drumPatterns = drumPatterns
        self.synthStepPatterns = synthStepPatterns
        self.masterFX = masterFX
        self.selectedTrackID = selectedTrackID ?? tracks.first?.id
    }

    public var durationBeats: Double {
        let maxClipEnd = tracks.flatMap(\.clips).map(\.endBeat).max() ?? 0
        return max(maxClipEnd, cycleEnabled ? cycleEndBeat : 0)
    }

    /// Lean default Studio Mode template: 1x Unified Drum Machine + 1x Synth.
    public static func defaultProject() -> StudioProjectDocument {
        let drumPattern = DrumPatternData.starterGroove()
        let drumTrack = StudioTrack(
            name: "Drums",
            color: .amber,
            instrument: .drums(.classic909()),
            clips: [
                TrackClip(
                    name: drumPattern.name,
                    startBeat: 0,
                    durationBeats: 16,
                    loopEnabled: true,
                    payload: .drumPattern(patternID: drumPattern.id)
                )
            ]
        )
        let synthTrack = StudioTrack(
            name: "Mini-3 Bass",
            color: .cyan,
            instrument: .synth(.starter(for: .mini3)),
            mixer: StudioTrackMixer(volume: 0.78, recordArmed: true),
            clips: [
                TrackClip(
                    name: "Bassline",
                    startBeat: 0,
                    durationBeats: 16,
                    loopEnabled: true,
                    payload: .midi(.starterBassline())
                )
            ]
        )
        return StudioProjectDocument(
            title: "Neues Studio-Projekt",
            tempo: 124.0,
            cycleEnabled: true,
            cycleStartBeat: 0,
            cycleEndBeat: 16,
            tracks: [drumTrack, synthTrack],
            drumPatterns: [drumPattern.id: drumPattern],
            selectedTrackID: drumTrack.id
        )
    }

    public func validate() throws {
        guard format == Self.formatIdentifier, (1...Self.currentVersion).contains(version) else {
            throw RackDocumentError.invalid("Unbekanntes Studio-Projektformat oder Version.")
        }
        guard tempo.isFinite, (20...240).contains(tempo),
              shuffle.isFinite, (0...1).contains(shuffle),
              (1...16).contains(beatsPerBar),
              cycleStartBeat.isFinite, cycleEndBeat.isFinite,
              cycleStartBeat >= 0, cycleEndBeat > cycleStartBeat, cycleEndBeat <= Self.maxTimelineBeats else {
            throw RackDocumentError.invalid("Ungültige Transport- oder Cycle-Parameter.")
        }
        guard tracks.count <= Self.maxTrackCount else {
            throw RackDocumentError.invalid("Maximal \(Self.maxTrackCount) Spuren im Studio Mode erlaubt.")
        }
        try masterFX.validate()
        for (_, pattern) in drumPatterns { try pattern.validate() }
        for (_, pattern) in synthStepPatterns { try pattern.validate() }

        var trackIDs = Set<UUID>()
        var clipIDs = Set<UUID>()
        for track in tracks {
            guard trackIDs.insert(track.id).inserted else {
                throw RackDocumentError.invalid("Doppelte Spur-ID im Studio-Projekt.")
            }
            try track.instrument.validate()
            try track.mixer.validate()
            if case let .drums(kit) = track.instrument {
                guard (0..<kit.pads.count).contains(track.selectedPadIndex) else {
                    throw RackDocumentError.invalid("Ungültige Pad-Auswahl auf Drum-Spur.")
                }
            }
            let sortedClips = track.clips.sorted { $0.startBeat < $1.startBeat }
            var previousEnd = 0.0
            for clip in sortedClips {
                guard clipIDs.insert(clip.id).inserted else {
                    throw RackDocumentError.invalid("Doppelte Clip-ID im Studio-Projekt.")
                }
                guard clip.startBeat.isFinite, clip.durationBeats.isFinite, clip.contentOffsetBeats.isFinite,
                      clip.startBeat >= 0, clip.durationBeats > 0, clip.contentOffsetBeats >= 0,
                      clip.endBeat <= Self.maxTimelineBeats,
                      clip.startBeat + 1e-6 >= previousEnd else {
                    throw RackDocumentError.invalid("Ungültige oder überlappende Region auf Spur \(track.name).")
                }
                previousEnd = clip.endBeat
                switch clip.payload {
                case let .drumPattern(patternID):
                    guard track.kind == .drums, drumPatterns[patternID] != nil else {
                        throw RackDocumentError.invalid("Fehlendes oder inkompatibles Drum-Pattern in Region.")
                    }
                case let .synthStepPattern(patternID):
                    guard track.kind == .synth, synthStepPatterns[patternID] != nil else {
                        throw RackDocumentError.invalid("Fehlendes oder inkompatibles Synth-Step-Pattern in Region.")
                    }
                case let .midi(midiData):
                    try midiData.validate()
                }
            }
        }
        if let selectedTrackID, !trackIDs.contains(selectedTrackID) {
            throw RackDocumentError.invalid("Ausgewählte Spur existiert nicht.")
        }
    }
}

public enum StudioDocumentCodec {
    public static func encode(_ document: StudioProjectDocument) throws -> Data {
        try document.validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(document)
    }

    public static func decode(_ data: Data) throws -> StudioProjectDocument {
        guard data.count <= RackDocumentCodec.maximumDocumentBytes else {
            throw RackDocumentError.invalid("Studio-Projektdatei ist zu groß.")
        }
        let doc = try JSONDecoder().decode(StudioProjectDocument.self, from: data)
        try doc.validate()
        return doc
    }

    public static func write(_ document: StudioProjectDocument, to url: URL) throws {
        try encode(document).write(to: url, options: .atomic)
    }
}
