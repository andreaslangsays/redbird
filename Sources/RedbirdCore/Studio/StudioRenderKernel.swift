import Foundation
import os.lock
import RedbirdNativeEngine

/// Immutable compiled representation of a StudioProjectDocument for real-time playback.
public struct StudioTimelineSnapshot {
    public struct CompiledClip {
        public let clipID: UUID
        public let startBeat: Double
        public let endBeat: Double
        public let contentOffsetBeats: Double
        public let contentLengthBeats: Double
        public let loopEnabled: Bool
        public let drumPattern: DrumPatternData?
        public let synthStepPattern: SynthStepPatternData?
        public let midiNotes: [SynthNoteEvent]?
    }

    public struct CompiledTrack {
        public let trackID: UUID
        public let slot: Int
        public let kind: StudioTrackKind
        public let synthEngine: SynthEngineKind
        public let clips: [CompiledClip]
    }

    public let revision: UInt64
    public let tempo: Double
    public let shuffle: Float
    public let beatsPerBar: Int
    public let cycleEnabled: Bool
    public let cycleStartBeat: Double
    public let cycleEndBeat: Double
    public let metronomeEnabled: Bool
    public let durationBeats: Double
    public let tracks: [CompiledTrack]

    public static func compile(from doc: StudioProjectDocument, revision: UInt64) -> StudioTimelineSnapshot {
        var compiledTracks: [CompiledTrack] = []
        compiledTracks.reserveCapacity(min(doc.tracks.count, StudioProjectDocument.maxTrackCount))

        for (slot, track) in doc.tracks.prefix(StudioProjectDocument.maxTrackCount).enumerated() {
            var compiledClips: [CompiledClip] = []
            compiledClips.reserveCapacity(track.clips.count)
            for clip in track.clips.sorted(by: { $0.startBeat < $1.startBeat }) {
                switch clip.payload {
                case let .drumPattern(patternID):
                    guard let pattern = doc.drumPatterns[patternID] else { continue }
                    compiledClips.append(CompiledClip(
                        clipID: clip.id,
                        startBeat: clip.startBeat,
                        endBeat: clip.endBeat,
                        contentOffsetBeats: clip.contentOffsetBeats,
                        contentLengthBeats: max(0.25, pattern.durationBeats),
                        loopEnabled: clip.loopEnabled,
                        drumPattern: pattern,
                        synthStepPattern: nil,
                        midiNotes: nil
                    ))
                case let .synthStepPattern(patternID):
                    guard let pattern = doc.synthStepPatterns[patternID] else { continue }
                    compiledClips.append(CompiledClip(
                        clipID: clip.id,
                        startBeat: clip.startBeat,
                        endBeat: clip.endBeat,
                        contentOffsetBeats: clip.contentOffsetBeats,
                        contentLengthBeats: max(0.25, pattern.durationBeats),
                        loopEnabled: clip.loopEnabled,
                        drumPattern: nil,
                        synthStepPattern: pattern,
                        midiNotes: nil
                    ))
                case let .midi(midiData):
                    let sortedNotes = midiData.notes.sorted { a, b in
                        if a.startBeat != b.startBeat { return a.startBeat < b.startBeat }
                        return a.id < b.id
                    }
                    compiledClips.append(CompiledClip(
                        clipID: clip.id,
                        startBeat: clip.startBeat,
                        endBeat: clip.endBeat,
                        contentOffsetBeats: clip.contentOffsetBeats,
                        contentLengthBeats: max(0.25, midiData.lengthBeats),
                        loopEnabled: clip.loopEnabled,
                        drumPattern: nil,
                        synthStepPattern: nil,
                        midiNotes: sortedNotes
                    ))
                }
            }
            let engineKind: SynthEngineKind
            if case let .synth(cfg) = track.instrument {
                engineKind = cfg.engine
            } else {
                engineKind = .tb303
            }
            compiledTracks.append(CompiledTrack(
                trackID: track.id,
                slot: slot,
                kind: track.kind,
                synthEngine: engineKind,
                clips: compiledClips
            ))
        }

        return StudioTimelineSnapshot(
            revision: revision,
            tempo: max(20, min(240, doc.tempo)),
            shuffle: max(0, min(1, doc.shuffle)),
            beatsPerBar: max(1, min(16, doc.beatsPerBar)),
            cycleEnabled: doc.cycleEnabled,
            cycleStartBeat: max(0, doc.cycleStartBeat),
            cycleEndBeat: max(doc.cycleStartBeat + 0.25, doc.cycleEndBeat),
            metronomeEnabled: doc.metronomeEnabled,
            durationBeats: max(4, doc.durationBeats),
            tracks: compiledTracks
        )
    }
}

public enum StudioEngineCommand {
    case play
    case stop
    case seek(Double)
    case configureTrack(slot: Int, kind: StudioTrackKind?)
    case setTrackParam(slot: Int, param: RedbirdStudioTrackParam, value: Float)
    case setPadParam(slot: Int, pad: Int, param: RedbirdStudioPadParam, value: Float)
    case setMasterParam(param: RedbirdStudioMasterParam, value: Float)
    case setPCFSteps([Float])
    case liveSynthNoteOn(slot: Int, note: UInt8, velocity: Float, accent: Bool)
    case liveSynthNoteOff(slot: Int, note: UInt8)
    case liveDrumHit(slot: Int, pad: Int, velocity: Float, accent: Bool, flam: Bool)
    case setScopeTrack(Int)
    case allNotesOff
}

public struct StudioTelemetry {
    public var isPlaying: Bool = false
    public var playheadBeat: Double = 0
    public var masterPeakL: Float = 0
    public var masterPeakR: Float = 0
    public var trackPeaks: [Float] = Array(repeating: 0, count: Int(REDBIRD_STUDIO_MAX_TRACKS))
    public var activeSteps: [Int] = Array(repeating: -1, count: Int(REDBIRD_STUDIO_MAX_TRACKS))
    public init() {}
}

/// Real-time render kernel owning `RedbirdStudioEngine` and executing the
/// multi-track clip/region scheduler for Pattern Regions and Free MIDI Regions.
public final class StudioRenderKernel {
    private static let subBlockSize = 64

    private var engine: OpaquePointer?
    public private(set) var sampleRate: Double = 44100
    public private(set) var maxFrames: Int = 1024

    // Non-blocking lock exchange between host and audio callback (audio uses trylock only)
    private var stateLock = os_unfair_lock()
    private var pendingSnapshot: StudioTimelineSnapshot?
    private var commandQueue: [StudioEngineCommand] = []
    private var sharedTelemetry = StudioTelemetry()

    // Audio-thread owned playback state
    private var activeSnapshot: StudioTimelineSnapshot?
    private var isPlaying = false
    private var playheadBeat: Double = 0
    private var previousBeat: Double = -1e-6

    // Active sequencer notes for clean note-off on stop/seek/loop/clip-end
    private struct ActiveSeqNote {
        var slot: Int
        var token: UInt64
        var offBeat: Double // absolute beat on timeline
        var isBass: Bool
        var midiNote: UInt8
    }
    private var activeSeqNotes: [ActiveSeqNote] = []

    // Live keyboard/MIDI note tokens keyed by (slot << 8 | midiNote)
    private var liveTokens: [Int: UInt64] = [:]

    // Pending substeps (ratchets) on drum patterns
    private struct PendingSubstep {
        var slot: Int
        var pad: Int
        var beat: Double
        var velocity: Float
        var accent: Bool
    }
    private var pendingSubsteps: [PendingSubstep] = []

    public init() {
        commandQueue.reserveCapacity(1024)
        activeSeqNotes.reserveCapacity(256)
        pendingSubsteps.reserveCapacity(64)
    }

    deinit {
        if let engine {
            redbird_studio_destroy(engine)
        }
    }

    public func prepare(sampleRate: Double, maxFrames: Int) {
        self.sampleRate = max(22050, min(192000, sampleRate))
        self.maxFrames = max(64, maxFrames)
        if let old = engine {
            redbird_studio_destroy(old)
        }
        engine = redbird_studio_create(self.sampleRate, Int32(self.maxFrames))
        activeSeqNotes.removeAll(keepingCapacity: true)
        pendingSubsteps.removeAll(keepingCapacity: true)
        liveTokens.removeAll(keepingCapacity: true)
    }

    // MARK: - Host API (called from MainActor / host thread)

    public func publishSnapshot(_ snapshot: StudioTimelineSnapshot) {
        os_unfair_lock_lock(&stateLock)
        pendingSnapshot = snapshot
        os_unfair_lock_unlock(&stateLock)
    }

    public func enqueue(_ command: StudioEngineCommand) {
        os_unfair_lock_lock(&stateLock)
        if commandQueue.count < 4096 {
            commandQueue.append(command)
        }
        os_unfair_lock_unlock(&stateLock)
    }

    /// Host-only lock-free sample staging for a Unified Drum Machine pad.
    public func loadPadSample(slot: Int, pad: Int, pcm: [Float], sourceSampleRate: Double) {
        guard let engine, !pcm.isEmpty else { return }
        pcm.withUnsafeBufferPointer { ptr in
            redbird_studio_load_pad_sample(engine, Int32(slot), Int32(pad), ptr.baseAddress, Int32(ptr.count), sourceSampleRate)
        }
    }

    /// Host-only Linn EPROM assignment for a Unified Drum Machine pad.
    public func setPadLinnPROM(slot: Int, pad: Int, era: Int, socket: Int, chipIndex: Int) {
        guard let engine else { return }
        redbird_studio_set_pad_linn_prom(engine, Int32(slot), Int32(pad), Int32(era), Int32(socket), Int32(chipIndex))
    }

    public func reclaimSamples() {
        guard let engine else { return }
        redbird_studio_reclaim_samples(engine)
    }

    public func copyScope(into frame: inout RedbirdScopeFrame) -> Bool {
        guard let engine else { return false }
        return redbird_studio_copy_scope(engine, &frame)
    }

    public func readTelemetry() -> StudioTelemetry {
        os_unfair_lock_lock(&stateLock)
        let copy = sharedTelemetry
        sharedTelemetry.masterPeakL = 0
        sharedTelemetry.masterPeakR = 0
        for i in 0..<sharedTelemetry.trackPeaks.count {
            sharedTelemetry.trackPeaks[i] = 0
        }
        os_unfair_lock_unlock(&stateLock)
        return copy
    }

    // MARK: - Audio Render Thread

    public func render(frameCount: Int, left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>) {
        guard let engine, frameCount > 0 else { return }

        var localCommands: [StudioEngineCommand] = []
        if os_unfair_lock_trylock(&stateLock) {
            if let snap = pendingSnapshot {
                activeSnapshot = snap
                pendingSnapshot = nil
            }
            if !commandQueue.isEmpty {
                swap(&localCommands, &commandQueue)
            }
            os_unfair_lock_unlock(&stateLock)
        }

        for cmd in localCommands {
            applyCommand(cmd, engine: engine)
        }

        var offset = 0
        while offset < frameCount {
            let chunk = min(Self.subBlockSize, frameCount - offset)
            if isPlaying, let snap = activeSnapshot {
                let beatsPerSecond = snap.tempo / 60.0
                let deltaBeats = (Double(chunk) / sampleRate) * beatsPerSecond
                advancePlayback(deltaBeats: deltaBeats, snapshot: snap, engine: engine)
            }
            redbird_studio_render(engine, Int32(chunk), left.advanced(by: offset), right.advanced(by: offset))
            offset += chunk
        }

        // Publish telemetry non-blockingly
        if os_unfair_lock_trylock(&stateLock) {
            sharedTelemetry.isPlaying = isPlaying
            sharedTelemetry.playheadBeat = playheadBeat
            var ml: Float = 0, mr: Float = 0
            redbird_studio_get_master_peaks(engine, &ml, &mr)
            sharedTelemetry.masterPeakL = max(sharedTelemetry.masterPeakL, ml)
            sharedTelemetry.masterPeakR = max(sharedTelemetry.masterPeakR, mr)
            for i in 0..<Int(REDBIRD_STUDIO_MAX_TRACKS) {
                var tl: Float = 0, tr: Float = 0
                redbird_studio_get_track_peaks(engine, Int32(i), &tl, &tr)
                sharedTelemetry.trackPeaks[i] = max(sharedTelemetry.trackPeaks[i], max(tl, tr))
            }
            if let snap = activeSnapshot {
                for i in 0..<sharedTelemetry.activeSteps.count {
                    sharedTelemetry.activeSteps[i] = -1
                }
                for track in snap.tracks where track.slot < sharedTelemetry.activeSteps.count {
                    if let clip = track.clips.first(where: { playheadBeat >= $0.startBeat && playheadBeat < $0.endBeat }) {
                        if let dp = clip.drumPattern {
                            let local = localBeat(globalBeat: playheadBeat, clip: clip)
                            let step = Int(floor(local / dp.stepDurationBeats)) % max(1, dp.stepCount)
                            sharedTelemetry.activeSteps[track.slot] = step
                        } else if let sp = clip.synthStepPattern {
                            let local = localBeat(globalBeat: playheadBeat, clip: clip)
                            let step = Int(floor(local / sp.stepDurationBeats)) % max(1, sp.stepCount)
                            sharedTelemetry.activeSteps[track.slot] = step
                        }
                    }
                }
            }
            os_unfair_lock_unlock(&stateLock)
        }
    }

    /// Synchronous offline helper: flushes all pending commands and snapshot before rendering.
    public func renderOffline(frameCount: Int, left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>) {
        guard let engine else { return }
        os_unfair_lock_lock(&stateLock)
        if let snap = pendingSnapshot {
            activeSnapshot = snap
            pendingSnapshot = nil
        }
        let cmds = commandQueue
        commandQueue.removeAll(keepingCapacity: true)
        os_unfair_lock_unlock(&stateLock)
        for cmd in cmds { applyCommand(cmd, engine: engine) }
        render(frameCount: frameCount, left: left, right: right)
    }

    private func applyCommand(_ command: StudioEngineCommand, engine: OpaquePointer) {
        switch command {
        case .play:
            if !isPlaying {
                isPlaying = true
                previousBeat = playheadBeat - 1e-6
            }
        case .stop:
            isPlaying = false
            releaseAllSequencerNotes(engine: engine)
            pendingSubsteps.removeAll(keepingCapacity: true)
        case let .seek(beat):
            let clamped = max(0, beat)
            releaseAllSequencerNotes(engine: engine)
            pendingSubsteps.removeAll(keepingCapacity: true)
            playheadBeat = clamped
            previousBeat = clamped - 1e-6
        case let .configureTrack(slot, kind):
            let cKind: Int32
            switch kind {
            case .none: cKind = Int32(REDBIRD_STUDIO_TRACK_NONE.rawValue)
            case .synth: cKind = Int32(REDBIRD_STUDIO_TRACK_SYNTH.rawValue)
            case .drums: cKind = Int32(REDBIRD_STUDIO_TRACK_DRUMS.rawValue)
            }
            _ = redbird_studio_configure_track(engine, Int32(slot), cKind)
        case let .setTrackParam(slot, param, value):
            redbird_studio_set_track_param(engine, Int32(slot), Int32(param.rawValue), value)
        case let .setPadParam(slot, pad, param, value):
            redbird_studio_set_drum_pad_param(engine, Int32(slot), Int32(pad), Int32(param.rawValue), value)
        case let .setMasterParam(param, value):
            redbird_studio_set_master_param(engine, Int32(param.rawValue), value)
        case let .setPCFSteps(steps):
            steps.withUnsafeBufferPointer { ptr in
                redbird_studio_set_pcf_steps(engine, ptr.baseAddress, Int32(ptr.count))
            }
        case let .liveSynthNoteOn(slot, note, velocity, accent):
            let key = (slot << 8) | Int(note)
            if let existing = liveTokens[key] {
                redbird_studio_note_off_synth(engine, Int32(slot), existing)
            }
            let token = redbird_studio_note_on_synth(engine, Int32(slot), note, velocity, accent, 0)
            if token != 0 { liveTokens[key] = token }
        case let .liveSynthNoteOff(slot, note):
            let key = (slot << 8) | Int(note)
            if let token = liveTokens.removeValue(forKey: key) {
                redbird_studio_note_off_synth(engine, Int32(slot), token)
            } else {
                redbird_studio_note_off_bass(engine, Int32(slot), note)
            }
        case let .liveDrumHit(slot, pad, velocity, accent, flam):
            redbird_studio_trigger_drum(engine, Int32(slot), Int32(pad), velocity, accent, flam)
        case let .setScopeTrack(slot):
            redbird_studio_set_scope_track(engine, Int32(slot))
        case .allNotesOff:
            releaseAllSequencerNotes(engine: engine)
            liveTokens.removeAll(keepingCapacity: true)
            pendingSubsteps.removeAll(keepingCapacity: true)
            redbird_studio_all_notes_off(engine)
        }
    }

    private func releaseAllSequencerNotes(engine: OpaquePointer) {
        for item in activeSeqNotes {
            if item.isBass {
                redbird_studio_note_off_bass(engine, Int32(item.slot), item.midiNote)
            } else {
                redbird_studio_note_off_synth(engine, Int32(item.slot), item.token)
            }
        }
        activeSeqNotes.removeAll(keepingCapacity: true)
    }

    private func advancePlayback(deltaBeats: Double, snapshot: StudioTimelineSnapshot, engine: OpaquePointer) {
        let startBeat = playheadBeat
        let endBeat = startBeat + deltaBeats

        if snapshot.cycleEnabled && startBeat < snapshot.cycleEndBeat && endBeat >= snapshot.cycleEndBeat {
            // Process segment up to cycleEndBeat, wrap cleanly to cycleStartBeat, then process remainder
            let firstEnd = snapshot.cycleEndBeat
            processBeatWindow(from: previousBeat, to: firstEnd, snapshot: snapshot, engine: engine)
            releaseAllSequencerNotes(engine: engine)
            pendingSubsteps.removeAll(keepingCapacity: true)

            let remainder = endBeat - firstEnd
            let wrappedStart = snapshot.cycleStartBeat
            playheadBeat = wrappedStart + remainder
            previousBeat = wrappedStart - 1e-6
            if remainder > 0 {
                processBeatWindow(from: previousBeat, to: playheadBeat, snapshot: snapshot, engine: engine)
                previousBeat = playheadBeat
            }
            return
        }

        processBeatWindow(from: previousBeat, to: endBeat, snapshot: snapshot, engine: engine)
        playheadBeat = endBeat
        previousBeat = endBeat

        // If not cycling and past song end + 4 bars tail, keep rolling gently or let user stop (DAW style)
        if !snapshot.cycleEnabled && endBeat > StudioProjectDocument.maxTimelineBeats {
            isPlaying = false
            releaseAllSequencerNotes(engine: engine)
        }
    }

    private func processBeatWindow(from prev: Double, to curr: Double, snapshot: StudioTimelineSnapshot, engine: OpaquePointer) {
        // 1. Release due sequencer note-offs
        var idx = 0
        while idx < activeSeqNotes.count {
            if activeSeqNotes[idx].offBeat <= curr {
                let item = activeSeqNotes.remove(at: idx)
                if item.isBass {
                    redbird_studio_note_off_bass(engine, Int32(item.slot), item.midiNote)
                } else {
                    redbird_studio_note_off_synth(engine, Int32(item.slot), item.token)
                }
            } else {
                idx += 1
            }
        }

        // 2. Fire due drum substeps (ratchets)
        idx = 0
        while idx < pendingSubsteps.count {
            if pendingSubsteps[idx].beat <= curr {
                let sub = pendingSubsteps.remove(at: idx)
                redbird_studio_trigger_drum(engine, Int32(sub.slot), Int32(sub.pad), sub.velocity, sub.accent, false)
            } else {
                idx += 1
            }
        }

        // 3. Metronome beat crossings
        if snapshot.metronomeEnabled {
            let prevBeatIdx = Int(floor(prev))
            let currBeatIdx = Int(floor(curr))
            if currBeatIdx > prevBeatIdx && currBeatIdx >= 0 {
                let isDownbeat = (currBeatIdx % max(1, snapshot.beatsPerBar)) == 0
                redbird_studio_trigger_metronome(engine, isDownbeat)
            }
        }

        // 4. Per-track clip evaluation
        for track in snapshot.tracks {
            for clip in track.clips {
                if clip.endBeat <= prev || clip.startBeat > curr { continue }
                let winStart = max(prev, clip.startBeat - 1e-7)
                let winEnd = min(curr, clip.endBeat)
                if winEnd <= winStart { continue }

                if let drumPattern = clip.drumPattern {
                    triggerDrumClip(track: track, clip: clip, pattern: drumPattern,
                                    winStart: winStart, winEnd: winEnd, shuffle: snapshot.shuffle, engine: engine)
                } else if let synthPattern = clip.synthStepPattern {
                    triggerSynthStepClip(track: track, clip: clip, pattern: synthPattern,
                                         winStart: winStart, winEnd: winEnd, shuffle: snapshot.shuffle, engine: engine)
                } else if let notes = clip.midiNotes {
                    triggerMIDIClip(track: track, clip: clip, notes: notes,
                                    winStart: winStart, winEnd: winEnd, engine: engine)
                }
            }
        }
    }

    private func localBeat(globalBeat: Double, clip: StudioTimelineSnapshot.CompiledClip) -> Double {
        let rel = max(0, globalBeat - clip.startBeat) + clip.contentOffsetBeats
        if clip.loopEnabled && clip.contentLengthBeats > 0 {
            return rel.truncatingRemainder(dividingBy: clip.contentLengthBeats)
        }
        return rel
    }

    private func shuffledStepOffset(step: Int, stepDur: Double, shuffle: Float, isTriplet: Bool) -> Double {
        guard !isTriplet, shuffle > 0.001, (step & 1) == 1 else { return 0 }
        return Double(shuffle) * stepDur * 0.33
    }

    private func triggerDrumClip(
        track: StudioTimelineSnapshot.CompiledTrack,
        clip: StudioTimelineSnapshot.CompiledClip,
        pattern: DrumPatternData,
        winStart: Double,
        winEnd: Double,
        shuffle: Float,
        engine: OpaquePointer
    ) {
        let stepDur = pattern.stepDurationBeats
        let loopLen = max(stepDur, pattern.durationBeats)
        let relStart = max(-1e-6, winStart - clip.startBeat) + clip.contentOffsetBeats
        let relEnd = max(0, winEnd - clip.startBeat) + clip.contentOffsetBeats

        let firstIter = max(0, Int(floor(max(0, relStart) / loopLen)))
        let lastIter = clip.loopEnabled ? Int(floor(relEnd / loopLen)) : 0

        for iter in firstIter...max(firstIter, lastIter) {
            let iterBase = Double(iter) * loopLen
            for step in 0..<pattern.stepCount {
                let stepPos = iterBase + Double(step) * stepDur + shuffledStepOffset(step: step, stepDur: stepDur, shuffle: shuffle, isTriplet: pattern.isTriplet)
                if stepPos > relStart && stepPos <= relEnd {
                    let absBeat = clip.startBeat + (stepPos - clip.contentOffsetBeats)
                    guard absBeat < clip.endBeat else { continue }
                    for pad in 0..<DrumPatternData.padCapacity {
                        let cell = pattern.padSteps[pad][step]
                        guard cell.active else { continue }
                        let vel = Float(cell.velocity) / 127.0
                        redbird_studio_trigger_drum(engine, Int32(track.slot), Int32(pad), vel, cell.accent, cell.flam)
                        if cell.substeps > 1 {
                            let subDur = stepDur / Double(cell.substeps)
                            for s in 1..<Int(cell.substeps) {
                                pendingSubsteps.append(PendingSubstep(
                                    slot: track.slot,
                                    pad: pad,
                                    beat: absBeat + Double(s) * subDur,
                                    velocity: max(0.15, vel * 0.85),
                                    accent: false
                                ))
                            }
                        }
                    }
                }
            }
        }
    }

    private func triggerSynthStepClip(
        track: StudioTimelineSnapshot.CompiledTrack,
        clip: StudioTimelineSnapshot.CompiledClip,
        pattern: SynthStepPatternData,
        winStart: Double,
        winEnd: Double,
        shuffle: Float,
        engine: OpaquePointer
    ) {
        let stepDur = pattern.stepDurationBeats
        let loopLen = max(stepDur, pattern.durationBeats)
        let relStart = max(-1e-6, winStart - clip.startBeat) + clip.contentOffsetBeats
        let relEnd = max(0, winEnd - clip.startBeat) + clip.contentOffsetBeats

        let firstIter = max(0, Int(floor(max(0, relStart) / loopLen)))
        let lastIter = clip.loopEnabled ? Int(floor(relEnd / loopLen)) : 0

        for iter in firstIter...max(firstIter, lastIter) {
            let iterBase = Double(iter) * loopLen
            for stepIdx in 0..<pattern.stepCount {
                let stepPos = iterBase + Double(stepIdx) * stepDur + shuffledStepOffset(step: stepIdx, stepDur: stepDur, shuffle: shuffle, isTriplet: pattern.isTriplet)
                if stepPos > relStart && stepPos <= relEnd {
                    let absBeat = clip.startBeat + (stepPos - clip.contentOffsetBeats)
                    guard absBeat < clip.endBeat else { continue }
                    let step = pattern.steps[stepIdx]
                    guard !step.isRest else { continue }
                    let midiNote = UInt8(max(0, min(127, step.midiNoteNumber)))
                    let gateDur = step.isSlide ? stepDur * 1.05 : stepDur * Double(max(0.1, min(0.98, step.gateFraction)))
                    if track.synthEngine == .tb303 {
                        redbird_studio_trigger_bass(engine, Int32(track.slot), midiNote, 0.9, step.isAccent, step.isSlide)
                        activeSeqNotes.append(ActiveSeqNote(
                            slot: track.slot,
                            token: 0,
                            offBeat: min(clip.endBeat, absBeat + gateDur),
                            isBass: true,
                            midiNote: midiNote
                        ))
                    } else {
                        let token = redbird_studio_note_on_synth(engine, Int32(track.slot), midiNote, 0.9, step.isAccent, 0)
                        if token != 0 {
                            activeSeqNotes.append(ActiveSeqNote(
                                slot: track.slot,
                                token: token,
                                offBeat: min(clip.endBeat, absBeat + gateDur),
                                isBass: false,
                                midiNote: midiNote
                            ))
                        }
                    }
                }
            }
        }
    }

    private func triggerMIDIClip(
        track: StudioTimelineSnapshot.CompiledTrack,
        clip: StudioTimelineSnapshot.CompiledClip,
        notes: [SynthNoteEvent],
        winStart: Double,
        winEnd: Double,
        engine: OpaquePointer
    ) {
        let loopLen = max(0.25, clip.contentLengthBeats)
        let relStart = max(-1e-6, winStart - clip.startBeat) + clip.contentOffsetBeats
        let relEnd = max(0, winEnd - clip.startBeat) + clip.contentOffsetBeats

        let firstIter = max(0, Int(floor(max(0, relStart) / loopLen)))
        let lastIter = clip.loopEnabled ? Int(floor(relEnd / loopLen)) : 0

        for iter in firstIter...max(firstIter, lastIter) {
            let iterBase = Double(iter) * loopLen
            for note in notes {
                let onset = iterBase + note.startBeat
                if onset > relStart && onset <= relEnd {
                    let absOnset = clip.startBeat + (onset - clip.contentOffsetBeats)
                    guard absOnset < clip.endBeat else { continue }
                    let absOff = min(clip.endBeat, absOnset + note.durationBeats)
                    if track.kind == .synth {
                        if track.synthEngine == .tb303 {
                            redbird_studio_trigger_bass(engine, Int32(track.slot), note.midiNote, note.velocity, note.isAccent, note.isSlide)
                            activeSeqNotes.append(ActiveSeqNote(
                                slot: track.slot,
                                token: 0,
                                offBeat: absOff,
                                isBass: true,
                                midiNote: note.midiNote
                            ))
                        } else {
                            let token = redbird_studio_note_on_synth(engine, Int32(track.slot), note.midiNote, note.velocity, note.isAccent, 0)
                            if token != 0 {
                                activeSeqNotes.append(ActiveSeqNote(
                                    slot: track.slot,
                                    token: token,
                                    offBeat: absOff,
                                    isBass: false,
                                    midiNote: note.midiNote
                                ))
                            }
                        }
                    } else if track.kind == .drums {
                        let pad = Int(note.midiNote) % DrumPatternData.padCapacity
                        redbird_studio_trigger_drum(engine, Int32(track.slot), Int32(pad), note.velocity, note.isAccent, false)
                    }
                }
            }
        }
    }
}
