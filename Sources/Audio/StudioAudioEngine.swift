import AVFoundation
import Combine
import Foundation
import RedbirdCore
import RedbirdNativeEngine

/// MainActor host and DAW controller for Redbird Studio Mode.
/// Owns the live `StudioProjectDocument`, Undo/Redo history, `StudioRenderKernel`,
/// sample cache, live MIDI/keyboard recording onto the timeline, and WAV export.
@MainActor public final class StudioAudioEngine: ObservableObject {
    @Published public var project: StudioProjectDocument
    @Published public var selectedTrackID: UUID? {
        didSet {
            project.selectedTrackID = selectedTrackID
            syncScopeTrack()
            ensureSelectedClipMatchesTrack()
        }
    }
    @Published public var selectedClipID: UUID?
    @Published public var isPlaying: Bool = false
    @Published public var isRecording: Bool = false {
        didSet {
            if !isRecording { finishLiveRecordingNotes() }
        }
    }
    @Published public var playheadBeat: Double = 0
    @Published public var masterPeakL: Float = 0
    @Published public var masterPeakR: Float = 0
    @Published public var trackPeaks: [UUID: Float] = [:]
    @Published public var activeSteps: [UUID: Int] = [:]
    @Published public var documentURL: URL?
    @Published public var statusMessage: String?
    @Published public private(set) var canUndo: Bool = false
    @Published public private(set) var canRedo: Bool = false
    @Published public var showsAudioExport: Bool = false

    public let kernel = StudioRenderKernel()
    public private(set) var sampleRate: Double = 44100

    private let avEngine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private var audioActive = false
    private var meterTimer: Timer?
    private var snapshotRevision: UInt64 = 1

    // Undo / Redo stacks
    private var undoStack: [StudioProjectDocument] = []
    private var redoStack: [StudioProjectDocument] = []
    private let maxUndoCount = 80

    // Cached decoded mono PCM samples: key -> (samples, sampleRate)
    private var pcmCache: [String: (samples: [Float], rate: Double)] = [:]
    private let bundledSampleURLs: [Int: URL] = DrumSampleManager.bundledURLs()
    private var packURLCache: [String: [Int: URL]] = [:]

    // Live DAW MIDI recording state
    private struct RecordingNote {
        let trackID: UUID
        let clipID: UUID
        let noteID: UInt32
        let midiNote: UInt8
        let startBeatInClip: Double
        let absoluteStartBeat: Double
    }
    private var activeRecordingNotes: [UInt8: RecordingNote] = [:]
    private var activeRecordingClipByTrack: [UUID: UUID] = [:]

    // Computer keyboard active note tracking
    private var heldKeyboardNotes: [UInt8: UUID] = [:]

    public init(startDevice: Bool = false) {
        let initial = StudioProjectDocument.defaultProject()
        self.project = initial
        self.selectedTrackID = initial.selectedTrackID ?? initial.tracks.first?.id
        self.selectedClipID = initial.tracks.first?.clips.first?.id

        kernel.prepare(sampleRate: sampleRate, maxFrames: 1024)
        syncAllToKernel(reloadSamples: true)

        if startDevice {
            startAudioEngine()
        }
    }

    deinit {
        meterTimer?.invalidate()
        avEngine.stop()
        if let sourceNode { avEngine.detach(sourceNode) }
    }

    // MARK: - Audio Hardware Lifecycle (allows clean Classic <-> Studio switching)

    public func startAudioEngine() {
        guard !audioActive else { return }
        let outFormat = avEngine.outputNode.outputFormat(forBus: 0)
        let rate = (outFormat.sampleRate.isFinite && outFormat.sampleRate >= 22050) ? outFormat.sampleRate : 44100
        if abs(rate - sampleRate) > 1.0 {
            sampleRate = rate
            kernel.prepare(sampleRate: rate, maxFrames: 1024)
            syncAllToKernel(reloadSamples: true)
        }
        guard let renderFormat = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else { return }
        let renderKernel = kernel
        let node = AVAudioSourceNode(format: renderFormat) { _, _, frameCount, audioBufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let frames = Int(frameCount)
            guard buffers.count >= 2,
                  let leftPtr = buffers[0].mData?.assumingMemoryBound(to: Float.self),
                  let rightPtr = buffers[1].mData?.assumingMemoryBound(to: Float.self) else {
                for buf in buffers {
                    if let p = buf.mData { memset(p, 0, Int(buf.mDataByteSize)) }
                }
                return noErr
            }
            memset(leftPtr, 0, frames * MemoryLayout<Float>.size)
            memset(rightPtr, 0, frames * MemoryLayout<Float>.size)
            renderKernel.render(frameCount: frames, left: leftPtr, right: rightPtr)
            return noErr
        }
        avEngine.attach(node)
        avEngine.connect(node, to: avEngine.mainMixerNode, format: renderFormat)
        sourceNode = node
        do {
            try avEngine.start()
            audioActive = true
            startMeterTimer()
        } catch {
            statusMessage = "Audio-Start fehlgeschlagen: \(error.localizedDescription)"
        }
    }

    public func stopAudioEngine() {
        stopPlayback()
        meterTimer?.invalidate()
        meterTimer = nil
        if audioActive {
            avEngine.stop()
            if let sourceNode {
                avEngine.detach(sourceNode)
                self.sourceNode = nil
            }
            audioActive = false
        }
    }

    private func startMeterTimer() {
        meterTimer?.invalidate()
        meterTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollTelemetry()
            }
        }
    }

    private func pollTelemetry() {
        let t = kernel.readTelemetry()
        if isPlaying != t.isPlaying { isPlaying = t.isPlaying }
        playheadBeat = t.playheadBeat
        masterPeakL = t.masterPeakL
        masterPeakR = t.masterPeakR
        var peaks: [UUID: Float] = [:]
        var steps: [UUID: Int] = [:]
        for (slot, track) in project.tracks.enumerated() where slot < t.trackPeaks.count {
            peaks[track.id] = t.trackPeaks[slot]
            steps[track.id] = t.activeSteps[slot]
        }
        trackPeaks = peaks
        activeSteps = steps
        kernel.reclaimSamples()
    }

    // MARK: - Transport

    public func togglePlayback() {
        if isPlaying { stopPlayback() } else { startPlayback() }
    }

    public func startPlayback() {
        if !audioActive { startAudioEngine() }
        publishTimeline()
        kernel.enqueue(.play)
        isPlaying = true
    }

    public func stopPlayback() {
        finishLiveRecordingNotes()
        activeRecordingClipByTrack.removeAll()
        kernel.enqueue(.stop)
        isPlaying = false
    }

    public func seek(toBeat beat: Double) {
        let clamped = max(0, min(StudioProjectDocument.maxTimelineBeats, beat))
        playheadBeat = clamped
        kernel.enqueue(.seek(clamped))
    }

    public func returnToZero() {
        seek(toBeat: project.cycleEnabled ? project.cycleStartBeat : 0)
    }

    public func setTempo(_ bpm: Double) {
        let clamped = max(20, min(240, bpm))
        guard abs(project.tempo - clamped) > 0.01 else { return }
        project.tempo = clamped
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_BPM, value: Float(clamped)))
        publishTimeline()
    }

    public func setShuffle(_ value: Float) {
        let clamped = max(0, min(1, value))
        project.shuffle = clamped
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_SHUFFLE, value: clamped))
        publishTimeline()
    }

    public func setCycle(enabled: Bool? = nil, startBeat: Double? = nil, endBeat: Double? = nil) {
        if let enabled { project.cycleEnabled = enabled }
        if let startBeat { project.cycleStartBeat = max(0, startBeat) }
        if let endBeat { project.cycleEndBeat = max(project.cycleStartBeat + 1.0, endBeat) }
        publishTimeline()
    }

    public func toggleMetronome() {
        project.metronomeEnabled.toggle()
        publishTimeline()
    }

    // MARK: - Undo / Redo

    private func pushUndoSnapshot() {
        undoStack.append(project)
        if undoStack.count > maxUndoCount { undoStack.removeFirst() }
        redoStack.removeAll()
        canUndo = !undoStack.isEmpty
        canRedo = false
    }

    public func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(project)
        project = previous
        selectedTrackID = project.selectedTrackID ?? project.tracks.first?.id
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
        syncAllToKernel(reloadSamples: true)
    }

    public func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(project)
        project = next
        selectedTrackID = project.selectedTrackID ?? project.tracks.first?.id
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
        syncAllToKernel(reloadSamples: true)
    }

    // MARK: - Track Management

    public var selectedTrack: StudioTrack? {
        guard let id = selectedTrackID else { return project.tracks.first }
        return project.tracks.first(where: { $0.id == id }) ?? project.tracks.first
    }

    public func trackSlot(for trackID: UUID) -> Int? {
        project.tracks.firstIndex(where: { $0.id == trackID })
    }

    @discardableResult
    public func addSynthTrack(engine: SynthEngineKind, name: String? = nil) -> StudioTrack? {
        guard project.tracks.count < StudioProjectDocument.maxTrackCount else {
            statusMessage = "Maximal \(StudioProjectDocument.maxTrackCount) Spuren erreicht."
            return nil
        }
        pushUndoSnapshot()
        let palette: [StudioTrackColor] = [.cyan, .cobalt, .violet, .magenta, .emerald, .gold]
        let color = palette[project.tracks.count % palette.count]
        let count = project.tracks.filter { $0.kind == .synth }.count + 1
        let midi = MIDIRegionData(notes: [], lengthBeats: 4.0)
        let clip = TrackClip(name: "\(engine.title) Clip", startBeat: 0, durationBeats: 16, loopEnabled: true, payload: .midi(midi))
        let track = StudioTrack(
            name: name ?? "\(engine.title) \(count)",
            color: color,
            instrument: .synth(.starter(for: engine)),
            mixer: StudioTrackMixer(volume: 0.78),
            clips: [clip]
        )
        project.tracks.append(track)
        selectedTrackID = track.id
        selectedClipID = clip.id
        syncAllToKernel(reloadSamples: false)
        return track
    }

    @discardableResult
    public func addDrumTrack(kit: UnifiedDrumKit, name: String? = nil) -> StudioTrack? {
        guard project.tracks.count < StudioProjectDocument.maxTrackCount else {
            statusMessage = "Maximal \(StudioProjectDocument.maxTrackCount) Spuren erreicht."
            return nil
        }
        pushUndoSnapshot()
        let pattern = DrumPatternData(name: "\(kit.name) Pattern", stepCount: 16)
        project.drumPatterns[pattern.id] = pattern
        let clip = TrackClip(name: pattern.name, startBeat: 0, durationBeats: 16, loopEnabled: true, payload: .drumPattern(patternID: pattern.id))
        let palette: [StudioTrackColor] = [.amber, .crimson, .gold, .emerald]
        let color = palette[project.tracks.count % palette.count]
        let track = StudioTrack(
            name: name ?? kit.name,
            color: color,
            instrument: .drums(kit),
            mixer: StudioTrackMixer(volume: 0.82),
            clips: [clip]
        )
        project.tracks.append(track)
        selectedTrackID = track.id
        selectedClipID = clip.id
        syncAllToKernel(reloadSamples: true)
        return track
    }

    public func deleteTrack(id: UUID) {
        guard let index = trackSlot(for: id) else { return }
        pushUndoSnapshot()
        project.tracks.remove(at: index)
        if selectedTrackID == id {
            selectedTrackID = project.tracks[safe: min(index, project.tracks.count - 1)]?.id
        }
        syncAllToKernel(reloadSamples: true)
    }

    public func duplicateTrack(id: UUID) {
        guard project.tracks.count < StudioProjectDocument.maxTrackCount,
              let index = trackSlot(for: id) else { return }
        pushUndoSnapshot()
        var copy = project.tracks[index]
        copy.id = UUID()
        copy.name += " Kopie"
        copy.clips = copy.clips.map { clip in
            var c = clip
            c.id = UUID()
            return c
        }
        project.tracks.insert(copy, at: index + 1)
        selectedTrackID = copy.id
        selectedClipID = copy.clips.first?.id
        syncAllToKernel(reloadSamples: true)
    }

    public func moveTrack(from source: Int, to destination: Int) {
        guard project.tracks.indices.contains(source),
              destination >= 0, destination < project.tracks.count, source != destination else { return }
        pushUndoSnapshot()
        let item = project.tracks.remove(at: source)
        project.tracks.insert(item, at: destination)
        syncAllToKernel(reloadSamples: true)
    }

    public func renameTrack(id: UUID, name: String) {
        guard let slot = trackSlot(for: id) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, project.tracks[slot].name != trimmed else { return }
        pushUndoSnapshot()
        project.tracks[slot].name = trimmed
    }

    public func setTrackColor(id: UUID, color: StudioTrackColor) {
        guard let slot = trackSlot(for: id) else { return }
        project.tracks[slot].color = color
    }

    // MARK: - Synth Controls

    public func updateSynthConfig(trackID: UUID, recordUndo: Bool = false, _ mutate: (inout SynthTrackConfig) -> Void) {
        guard let slot = trackSlot(for: trackID),
              case var .synth(cfg) = project.tracks[slot].instrument else { return }
        if recordUndo { pushUndoSnapshot() }
        mutate(&cfg)
        project.tracks[slot].instrument = .synth(cfg)
        syncSynthParameters(slot: slot, cfg: cfg)
        publishTimeline()
    }

    // MARK: - Unified Drum Machine Controls

    public func selectDrumPad(trackID: UUID, padIndex: Int) {
        guard let slot = trackSlot(for: trackID),
              case let .drums(kit) = project.tracks[slot].instrument,
              kit.pads.indices.contains(padIndex) else { return }
        project.tracks[slot].selectedPadIndex = padIndex
    }

    public func updateDrumKit(trackID: UUID, recordUndo: Bool = false, _ mutate: (inout UnifiedDrumKit) -> Void) {
        guard let slot = trackSlot(for: trackID),
              case var .drums(kit) = project.tracks[slot].instrument else { return }
        if recordUndo { pushUndoSnapshot() }
        mutate(&kit)
        project.tracks[slot].instrument = .drums(kit)
        syncDrumKitParameters(slot: slot, kit: kit, reloadSamples: false)
    }

    public func updateDrumPad(trackID: UUID, padIndex: Int, recordUndo: Bool = false, _ mutate: (inout DrumPadConfig) -> Void) {
        guard let slot = trackSlot(for: trackID),
              case var .drums(kit) = project.tracks[slot].instrument,
              kit.pads.indices.contains(padIndex) else { return }
        if recordUndo { pushUndoSnapshot() }
        let oldSource = kit.pads[padIndex].source
        mutate(&kit.pads[padIndex])
        project.tracks[slot].instrument = .drums(kit)
        syncDrumPadParameters(slot: slot, padIndex: padIndex, pad: kit.pads[padIndex])
        if kit.pads[padIndex].source != oldSource {
            loadPadAudioSource(slot: slot, padIndex: padIndex, source: kit.pads[padIndex].source)
        }
    }

    public func applyDrumKitPreset(trackID: UUID, kit: UnifiedDrumKit) {
        guard let slot = trackSlot(for: trackID), project.tracks[slot].kind == .drums else { return }
        pushUndoSnapshot()
        project.tracks[slot].instrument = .drums(kit)
        project.tracks[slot].selectedPadIndex = min(project.tracks[slot].selectedPadIndex, max(0, kit.pads.count - 1))
        syncDrumKitParameters(slot: slot, kit: kit, reloadSamples: true)
    }

    public func addDrumPad(trackID: UUID) {
        guard let slot = trackSlot(for: trackID),
              case var .drums(kit) = project.tracks[slot].instrument,
              kit.pads.count < UnifiedDrumKit.maxPadCount else { return }
        pushUndoSnapshot()
        let nextID = kit.pads.count
        let pad = DrumPadConfig(
            id: nextID,
            name: "Perc \(nextID + 1)",
            shortLabel: "P\(nextID + 1)",
            icon: .perc,
            color: .violet,
            source: .factorySample(1010)
        )
        kit.pads.append(pad)
        project.tracks[slot].instrument = .drums(kit)
        project.tracks[slot].selectedPadIndex = nextID
        syncDrumPadParameters(slot: slot, padIndex: nextID, pad: pad)
        loadPadAudioSource(slot: slot, padIndex: nextID, source: pad.source)
    }

    // MARK: - Mixer & Master FX

    public func updateTrackMixer(trackID: UUID, _ mutate: (inout StudioTrackMixer) -> Void) {
        guard let slot = trackSlot(for: trackID) else { return }
        var mixer = project.tracks[slot].mixer
        mutate(&mixer)
        project.tracks[slot].mixer = mixer
        syncTrackMixer(slot: slot, mixer: mixer)
    }

    public func clearAllMutes() {
        var changed = false
        for slot in project.tracks.indices where project.tracks[slot].mixer.muted {
            project.tracks[slot].mixer.muted = false
            syncTrackMixer(slot: slot, mixer: project.tracks[slot].mixer)
            changed = true
        }
        if changed { objectWillChange.send() }
    }

    public func clearAllSolos() {
        var changed = false
        for slot in project.tracks.indices where project.tracks[slot].mixer.soloed {
            project.tracks[slot].mixer.soloed = false
            syncTrackMixer(slot: slot, mixer: project.tracks[slot].mixer)
            changed = true
        }
        if changed { objectWillChange.send() }
    }

    public func updateMasterFX(_ mutate: (inout StudioMasterFX) -> Void) {
        mutate(&project.masterFX)
        syncMasterFX()
    }

    // MARK: - Region / Clip Editing (Track Area)

    @discardableResult
    public func createClip(trackID: UUID, startBeat: Double, durationBeats: Double = 4.0, preferStepPattern: Bool = false) -> TrackClip? {
        guard let slot = trackSlot(for: trackID) else { return nil }
        pushUndoSnapshot()
        let snappedStart = max(0, startBeat)
        let track = project.tracks[slot]
        let clip: TrackClip
        if track.kind == .drums {
            let pat = DrumPatternData(name: "\(track.name) \(project.drumPatterns.count + 1)", stepCount: 16)
            project.drumPatterns[pat.id] = pat
            clip = TrackClip(name: pat.name, startBeat: snappedStart, durationBeats: max(1, durationBeats), loopEnabled: true, payload: .drumPattern(patternID: pat.id))
        } else if preferStepPattern {
            let pat = SynthStepPatternData(name: "\(track.name) Step \(project.synthStepPatterns.count + 1)", stepCount: 16)
            project.synthStepPatterns[pat.id] = pat
            clip = TrackClip(name: pat.name, startBeat: snappedStart, durationBeats: max(1, durationBeats), loopEnabled: true, payload: .synthStepPattern(patternID: pat.id))
        } else {
            let midi = MIDIRegionData(notes: [], lengthBeats: max(1, durationBeats))
            clip = TrackClip(name: "\(track.name) MIDI", startBeat: snappedStart, durationBeats: max(1, durationBeats), loopEnabled: true, payload: .midi(midi))
        }
        insertNonOverlapping(clip: clip, intoSlot: slot)
        selectedTrackID = trackID
        selectedClipID = clip.id
        publishTimeline()
        return clip
    }

    public func moveClip(trackID: UUID, clipID: UUID, newStartBeat: Double, targetTrackID: UUID? = nil) {
        guard let srcSlot = trackSlot(for: trackID),
              let clipIdx = project.tracks[srcSlot].clips.firstIndex(where: { $0.id == clipID }) else { return }
        let dstTrackID = targetTrackID ?? trackID
        guard let dstSlot = trackSlot(for: dstTrackID),
              project.tracks[dstSlot].kind == project.tracks[srcSlot].kind else { return }
        pushUndoSnapshot()
        var clip = project.tracks[srcSlot].clips.remove(at: clipIdx)
        clip.startBeat = max(0, newStartBeat)
        insertNonOverlapping(clip: clip, intoSlot: dstSlot)
        selectedTrackID = dstTrackID
        selectedClipID = clip.id
        publishTimeline()
    }

    public func resizeClip(trackID: UUID, clipID: UUID, newDurationBeats: Double) {
        guard let slot = trackSlot(for: trackID),
              let idx = project.tracks[slot].clips.firstIndex(where: { $0.id == clipID }) else { return }
        let clamped = max(0.25, min(StudioProjectDocument.maxTimelineBeats - project.tracks[slot].clips[idx].startBeat, newDurationBeats))
        pushUndoSnapshot()
        project.tracks[slot].clips[idx].durationBeats = clamped
        resolveOverlaps(inSlot: slot, keepingClipID: clipID)
        publishTimeline()
    }

    public func duplicateClip(trackID: UUID, clipID: UUID, asAlias: Bool = false) {
        guard let slot = trackSlot(for: trackID),
              let clip = project.tracks[slot].clips.first(where: { $0.id == clipID }) else { return }
        pushUndoSnapshot()
        var copy = clip
        copy.id = UUID()
        copy.startBeat = clip.endBeat
        if !asAlias {
            switch copy.payload {
            case let .drumPattern(pid):
                if var pat = project.drumPatterns[pid] {
                    pat.id = UUID()
                    pat.name += " (Kopie)"
                    project.drumPatterns[pat.id] = pat
                    copy.payload = .drumPattern(patternID: pat.id)
                    copy.name = pat.name
                }
            case let .synthStepPattern(pid):
                if var pat = project.synthStepPatterns[pid] {
                    pat.id = UUID()
                    pat.name += " (Kopie)"
                    project.synthStepPatterns[pat.id] = pat
                    copy.payload = .synthStepPattern(patternID: pat.id)
                    copy.name = pat.name
                }
            case .midi:
                copy.name += " (Kopie)"
            }
        }
        insertNonOverlapping(clip: copy, intoSlot: slot)
        selectedClipID = copy.id
        publishTimeline()
    }

    public func makeClipUnique(trackID: UUID, clipID: UUID) {
        guard let slot = trackSlot(for: trackID),
              let idx = project.tracks[slot].clips.firstIndex(where: { $0.id == clipID }) else { return }
        let clip = project.tracks[slot].clips[idx]
        switch clip.payload {
        case let .drumPattern(pid):
            guard var pat = project.drumPatterns[pid] else { return }
            pushUndoSnapshot()
            pat.id = UUID()
            pat.name += " *"
            project.drumPatterns[pat.id] = pat
            project.tracks[slot].clips[idx].payload = .drumPattern(patternID: pat.id)
            project.tracks[slot].clips[idx].name = pat.name
            publishTimeline()
        case let .synthStepPattern(pid):
            guard var pat = project.synthStepPatterns[pid] else { return }
            pushUndoSnapshot()
            pat.id = UUID()
            pat.name += " *"
            project.synthStepPatterns[pat.id] = pat
            project.tracks[slot].clips[idx].payload = .synthStepPattern(patternID: pat.id)
            project.tracks[slot].clips[idx].name = pat.name
            publishTimeline()
        case .midi:
            break
        }
    }

    public func splitClip(trackID: UUID, clipID: UUID, atBeat splitBeat: Double) {
        guard let slot = trackSlot(for: trackID),
              let idx = project.tracks[slot].clips.firstIndex(where: { $0.id == clipID }) else { return }
        let clip = project.tracks[slot].clips[idx]
        guard splitBeat > clip.startBeat + 0.25 && splitBeat < clip.endBeat - 0.25 else { return }
        pushUndoSnapshot()
        let firstDur = splitBeat - clip.startBeat
        let secondDur = clip.endBeat - splitBeat
        project.tracks[slot].clips[idx].durationBeats = firstDur
        var rightClip = clip
        rightClip.id = UUID()
        rightClip.startBeat = splitBeat
        rightClip.durationBeats = secondDur
        rightClip.contentOffsetBeats = clip.contentOffsetBeats + firstDur
        project.tracks[slot].clips.insert(rightClip, at: idx + 1)
        selectedClipID = rightClip.id
        publishTimeline()
    }

    public func deleteClip(trackID: UUID, clipID: UUID) {
        guard let slot = trackSlot(for: trackID),
              let idx = project.tracks[slot].clips.firstIndex(where: { $0.id == clipID }) else { return }
        pushUndoSnapshot()
        project.tracks[slot].clips.remove(at: idx)
        if selectedClipID == clipID {
            selectedClipID = project.tracks[slot].clips.first?.id
        }
        publishTimeline()
    }

    private func insertNonOverlapping(clip: TrackClip, intoSlot slot: Int) {
        project.tracks[slot].clips.append(clip)
        resolveOverlaps(inSlot: slot, keepingClipID: clip.id)
    }

    private func resolveOverlaps(inSlot slot: Int, keepingClipID: UUID) {
        guard let keeper = project.tracks[slot].clips.first(where: { $0.id == keepingClipID }) else { return }
        var updated: [TrackClip] = []
        for other in project.tracks[slot].clips {
            if other.id == keepingClipID {
                updated.append(other)
                continue
            }
            if other.endBeat <= keeper.startBeat || other.startBeat >= keeper.endBeat {
                updated.append(other)
            } else if other.startBeat < keeper.startBeat {
                var trimmed = other
                trimmed.durationBeats = keeper.startBeat - other.startBeat
                if trimmed.durationBeats >= 0.25 { updated.append(trimmed) }
            } else if other.endBeat > keeper.endBeat {
                var trimmed = other
                let delta = keeper.endBeat - other.startBeat
                trimmed.startBeat = keeper.endBeat
                trimmed.durationBeats = other.endBeat - keeper.endBeat
                trimmed.contentOffsetBeats += delta
                if trimmed.durationBeats >= 0.25 { updated.append(trimmed) }
            }
        }
        project.tracks[slot].clips = updated.sorted { $0.startBeat < $1.startBeat }
    }

    // MARK: - Drum Pattern Editing (Per-Pad Individual Accent!)

    public func editDrumCell(patternID: UUID, pad: Int, step: Int, cell: DrumStepCell, recordUndo: Bool = false) {
        guard var pat = project.drumPatterns[patternID] else { return }
        if recordUndo { pushUndoSnapshot() }
        pat.setCell(pad: pad, step: step, cell)
        project.drumPatterns[patternID] = pat
        publishTimeline()
    }

    public func toggleDrumStep(patternID: UUID, pad: Int, step: Int, velocity: UInt8 = 100, accent: Bool = false, flam: Bool = false) {
        guard var pat = project.drumPatterns[patternID] else { return }
        pushUndoSnapshot()
        pat.toggleStep(pad: pad, step: step, accent: accent, velocity: velocity, flam: flam)
        project.drumPatterns[patternID] = pat
        publishTimeline()
    }

    public func toggleDrumStepAccent(patternID: UUID, pad: Int, step: Int) {
        guard var pat = project.drumPatterns[patternID] else { return }
        pushUndoSnapshot()
        pat.toggleAccent(pad: pad, step: step)
        project.drumPatterns[patternID] = pat
        publishTimeline()
    }

    public func resizeDrumPattern(patternID: UUID, stepCount: Int) {
        guard var pat = project.drumPatterns[patternID] else { return }
        pushUndoSnapshot()
        pat.stepCount = max(1, min(DrumPatternData.stepCapacity, stepCount))
        project.drumPatterns[patternID] = pat
        publishTimeline()
    }

    public func shiftDrumPattern(patternID: UUID, by delta: Int) {
        guard var pat = project.drumPatterns[patternID] else { return }
        pushUndoSnapshot()
        pat.shift(by: delta)
        project.drumPatterns[patternID] = pat
        publishTimeline()
    }

    public func clearDrumPattern(patternID: UUID) {
        guard var pat = project.drumPatterns[patternID] else { return }
        pushUndoSnapshot()
        pat.clear()
        project.drumPatterns[patternID] = pat
        publishTimeline()
    }

    // MARK: - MIDI Region Editing (Piano Roll)

    public func updateMIDIRegion(trackID: UUID, clipID: UUID, recordUndo: Bool = true, _ mutate: (inout MIDIRegionData) -> Void) {
        guard let slot = trackSlot(for: trackID),
              let idx = project.tracks[slot].clips.firstIndex(where: { $0.id == clipID }),
              case var .midi(midiData) = project.tracks[slot].clips[idx].payload else { return }
        if recordUndo { pushUndoSnapshot() }
        mutate(&midiData)
        project.tracks[slot].clips[idx].payload = .midi(midiData)
        publishTimeline()
    }

    public func quantizeMIDIRegion(
        trackID: UUID,
        clipID: UUID,
        gridBeats: Double,
        quantizeLength: Bool = true,
        noteIDs: Set<UInt32>? = nil
    ) {
        guard gridBeats > 0 else { return }
        updateMIDIRegion(trackID: trackID, clipID: clipID, recordUndo: true) { midi in
            for i in midi.notes.indices {
                if let noteIDs, !noteIDs.contains(midi.notes[i].id) { continue }
                let snappedStart = (midi.notes[i].startBeat / gridBeats).rounded() * gridBeats
                let maxStart = max(0, midi.lengthBeats - gridBeats)
                midi.notes[i].startBeat = max(0, min(maxStart, snappedStart))
                if quantizeLength {
                    let snappedDur = max(gridBeats, (midi.notes[i].durationBeats / gridBeats).rounded() * gridBeats)
                    midi.notes[i].durationBeats = max(0.0625, min(midi.lengthBeats - midi.notes[i].startBeat, snappedDur))
                } else {
                    midi.notes[i].durationBeats = max(0.0625, min(midi.lengthBeats - midi.notes[i].startBeat, midi.notes[i].durationBeats))
                }
            }
            midi.notes.sort { ($0.startBeat, $0.id) < ($1.startBeat, $1.id) }
        }
    }

    // MARK: - Live Playing & Free DAW Recording

    public func liveNoteOn(midiNote: UInt8, velocity: Float = 0.85, accent: Bool = false, trackID: UUID? = nil) {
        guard let targetID = trackID ?? armedOrSelectedTrackID(),
              let slot = trackSlot(for: targetID) else { return }
        let track = project.tracks[slot]
        if track.kind == .drums {
            let pad = Int(midiNote) % max(1, UnifiedDrumKit.maxPadCount)
            liveDrumHit(trackID: targetID, pad: pad, velocity: velocity, accent: accent, flam: false)
            return
        }
        kernel.enqueue(.liveSynthNoteOn(slot: slot, note: midiNote, velocity: velocity, accent: accent))
        heldKeyboardNotes[midiNote] = targetID

        // Free DAW Recording directly into a growing MIDI Region on the timeline!
        if isRecording && isPlaying {
            recordLiveSynthNoteOn(trackID: targetID, slot: slot, midiNote: midiNote, velocity: velocity, accent: accent)
        }
    }

    public func liveNoteOff(midiNote: UInt8, trackID: UUID? = nil) {
        let targetID = trackID ?? heldKeyboardNotes.removeValue(forKey: midiNote) ?? armedOrSelectedTrackID()
        guard let targetID, let slot = trackSlot(for: targetID) else { return }
        if project.tracks[slot].kind == .synth {
            kernel.enqueue(.liveSynthNoteOff(slot: slot, note: midiNote))
            recordLiveSynthNoteOff(midiNote: midiNote)
        }
    }

    public func liveDrumHit(trackID: UUID, pad: Int, velocity: Float = 0.85, accent: Bool = false, flam: Bool = false) {
        guard let slot = trackSlot(for: trackID), project.tracks[slot].kind == .drums else { return }
        kernel.enqueue(.liveDrumHit(slot: slot, pad: pad, velocity: velocity, accent: accent, flam: flam))

        // Live step overdub onto active Drum Pattern Region when recording
        if isRecording && isPlaying {
            let beat = playheadBeat
            if let clip = project.tracks[slot].clips.first(where: { beat >= $0.startBeat && beat < $0.endBeat }),
               case let .drumPattern(patternID) = clip.payload,
               var pat = project.drumPatterns[patternID] {
                let rel = (beat - clip.startBeat + clip.contentOffsetBeats)
                let local = clip.loopEnabled ? rel.truncatingRemainder(dividingBy: max(0.25, pat.durationBeats)) : rel
                let step = Int((local / pat.stepDurationBeats).rounded()) % max(1, pat.stepCount)
                let velByte = UInt8(max(1, min(127, Int((velocity * 127.0).rounded()))))
                pat.setCell(pad: pad, step: step, .hit(velocity: velByte, accent: accent || velByte >= 112, flam: flam))
                project.drumPatterns[patternID] = pat
                publishTimeline()
            }
        }
    }

    private func armedOrSelectedTrackID() -> UUID? {
        if let armed = project.tracks.first(where: { $0.mixer.recordArmed }) { return armed.id }
        return selectedTrackID ?? project.tracks.first?.id
    }

    private func recordLiveSynthNoteOn(trackID: UUID, slot: Int, midiNote: UInt8, velocity: Float, accent: Bool) {
        let beat = max(0, playheadBeat)
        // Find existing MIDI region under playhead, or reuse active recording clip, or create one right here!
        var targetClipID = activeRecordingClipByTrack[trackID]
        if let cid = targetClipID,
           let clip = project.tracks[slot].clips.first(where: { $0.id == cid }),
           case .midi = clip.payload,
           beat >= clip.startBeat {
            // Keep extending this live take
        } else if let existing = project.tracks[slot].clips.first(where: { clip in
            guard beat >= clip.startBeat && beat < clip.endBeat else { return false }
            if case .midi = clip.payload { return true }
            return false
        }) {
            targetClipID = existing.id
            activeRecordingClipByTrack[trackID] = existing.id
        } else {
            let barStart = floor(beat / Double(project.beatsPerBar)) * Double(project.beatsPerBar)
            let initialLen = Double(project.beatsPerBar)
            let midi = MIDIRegionData(notes: [], lengthBeats: initialLen)
            let newClip = TrackClip(
                name: "Aufnahme",
                startBeat: barStart,
                durationBeats: initialLen,
                loopEnabled: false,
                payload: .midi(midi)
            )
            insertNonOverlapping(clip: newClip, intoSlot: slot)
            targetClipID = newClip.id
            activeRecordingClipByTrack[trackID] = newClip.id
            selectedClipID = newClip.id
        }

        guard let clipID = targetClipID,
              let clipIdx = project.tracks[slot].clips.firstIndex(where: { $0.id == clipID }),
              case var .midi(midi) = project.tracks[slot].clips[clipIdx].payload else { return }

        let clip = project.tracks[slot].clips[clipIdx]
        let localStart = max(0, beat - clip.startBeat)
        // Auto-grow region in bar increments as player records past current end
        let barBeats = Double(max(1, project.beatsPerBar))
        let requiredLength = max(midi.lengthBeats, ceil((localStart + 0.5) / barBeats) * barBeats)
        if requiredLength > midi.lengthBeats {
            midi.lengthBeats = requiredLength
            project.tracks[slot].clips[clipIdx].durationBeats = max(project.tracks[slot].clips[clipIdx].durationBeats, requiredLength)
        }
        let nextID = (midi.notes.map(\.id).max() ?? 0) + 1
        let note = SynthNoteEvent(
            id: nextID,
            midiNote: midiNote,
            startBeat: localStart,
            durationBeats: 0.25,
            velocity: max(0.05, min(1, velocity)),
            isAccent: accent
        )
        midi.notes.append(note)
        project.tracks[slot].clips[clipIdx].payload = .midi(midi)
        activeRecordingNotes[midiNote] = RecordingNote(
            trackID: trackID,
            clipID: clipID,
            noteID: nextID,
            midiNote: midiNote,
            startBeatInClip: localStart,
            absoluteStartBeat: beat
        )
        publishTimeline()
    }

    private func recordLiveSynthNoteOff(midiNote: UInt8) {
        guard let pending = activeRecordingNotes.removeValue(forKey: midiNote),
              let slot = trackSlot(for: pending.trackID),
              let clipIdx = project.tracks[slot].clips.firstIndex(where: { $0.id == pending.clipID }),
              case var .midi(midi) = project.tracks[slot].clips[clipIdx].payload,
              let noteIdx = midi.notes.firstIndex(where: { $0.id == pending.noteID }) else { return }
        let rawDuration = max(0.0625, playheadBeat - pending.absoluteStartBeat)
        let barBeats = Double(max(1, project.beatsPerBar))
        let neededLen = max(midi.lengthBeats, ceil((pending.startBeatInClip + rawDuration) / barBeats) * barBeats)
        midi.lengthBeats = min(MIDIRegionData.maxLengthBeats, neededLen)
        midi.notes[noteIdx].durationBeats = min(midi.lengthBeats - pending.startBeatInClip, rawDuration)
        project.tracks[slot].clips[clipIdx].durationBeats = max(project.tracks[slot].clips[clipIdx].durationBeats, midi.lengthBeats)
        project.tracks[slot].clips[clipIdx].payload = .midi(midi)
        publishTimeline()
    }

    private func finishLiveRecordingNotes() {
        for note in Array(activeRecordingNotes.keys) {
            recordLiveSynthNoteOff(midiNote: note)
        }
    }

    // MARK: - Persistence, Classic Import & Audio Export

    public func newProject() {
        stopPlayback()
        undoStack.removeAll()
        redoStack.removeAll()
        canUndo = false
        canRedo = false
        project = .defaultProject()
        documentURL = nil
        selectedTrackID = project.selectedTrackID
        selectedClipID = project.tracks.first?.clips.first?.id
        syncAllToKernel(reloadSamples: true)
    }

    public func loadProject(_ doc: StudioProjectDocument, url: URL? = nil) {
        stopPlayback()
        undoStack.removeAll()
        redoStack.removeAll()
        canUndo = false
        canRedo = false
        project = doc
        documentURL = url
        selectedTrackID = doc.selectedTrackID ?? doc.tracks.first?.id
        ensureSelectedClipMatchesTrack()
        syncAllToKernel(reloadSamples: true)
    }

    public func importClassicSong(_ classic: RackSongDocument) {
        let converted = ClassicToStudioConverter.convert(classic)
        loadProject(converted, url: nil)
        statusMessage = "Classic-Song „\(classic.title)“ in Studio Mode konvertiert."
    }

    public func saveProject(to url: URL) throws {
        try StudioDocumentCodec.write(project, to: url)
        documentURL = url
        statusMessage = "Projekt gespeichert."
    }

    public func openProject(from url: URL) throws {
        let data = try Data(contentsOf: url)
        let doc = try StudioDocumentCodec.decode(data)
        loadProject(doc, url: url)
    }

    private static var autoSaveURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("Redbird", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("autosave.redbirdstudio")
    }

    public func autoSave() {
        try? StudioDocumentCodec.write(project, to: Self.autoSaveURL)
    }

    public func restoreAutoSaveIfAvailable() {
        guard FileManager.default.fileExists(atPath: Self.autoSaveURL.path),
              let data = try? Data(contentsOf: Self.autoSaveURL),
              let doc = try? StudioDocumentCodec.decode(data) else { return }
        loadProject(doc, url: nil)
    }

    /// Renders the Studio project offline to a 24-bit stereo WAV file.
    public func exportWAV(to destination: URL, tailSeconds: Double = 2.0) async throws {
        let beats = max(4.0, project.durationBeats)
        let offline = StudioAudioEngine(startDevice: false)
        offline.loadProject(project)
        offline.project.cycleEnabled = false
        offline.project.metronomeEnabled = false
        offline.publishTimeline()
        offline.kernel.enqueue(.seek(0))
        offline.kernel.enqueue(.play)

        let rate = offline.sampleRate
        let musicFrames = Int((beats * 60.0 / offline.project.tempo * rate).rounded())
        let totalFrames = musicFrames + Int((max(0, min(15, tailSeconds)) * rate).rounded())
        let staging = destination.deletingLastPathComponent().appendingPathComponent(".redbird-studio-\(UUID()).wav")
        defer { try? FileManager.default.removeItem(at: staging) }

        let file = try AVAudioFile(forWriting: staging, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: rate,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 24
        ], commonFormat: .pcmFormatFloat32, interleaved: false)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 1024),
              let channels = buffer.floatChannelData else {
            throw RackDocumentError.invalid("WAV-Puffer konnte nicht erstellt werden.")
        }

        var written = 0
        while written < totalFrames {
            try Task.checkCancellation()
            let count = min(1024, totalFrames - written)
            buffer.frameLength = AVAudioFrameCount(count)
            offline.kernel.renderOffline(frameCount: count, left: channels[0], right: channels[1])
            try file.write(from: buffer)
            written += count
            if written.isMultiple(of: 8192) { try await Task.sleep(for: .milliseconds(1)) }
        }
        if #available(macOS 15, *) { file.close() }
        let fm = FileManager.default
        if fm.fileExists(atPath: destination.path) {
            _ = try fm.replaceItemAt(destination, withItemAt: staging)
        } else {
            try fm.moveItem(at: staging, to: destination)
        }
    }

    // MARK: - Kernel Synchronization

    public func publishTimeline() {
        snapshotRevision &+= 1
        let snap = StudioTimelineSnapshot.compile(from: project, revision: snapshotRevision)
        kernel.publishSnapshot(snap)
    }

    private func syncScopeTrack() {
        if let id = selectedTrackID, let slot = trackSlot(for: id) {
            kernel.enqueue(.setScopeTrack(slot))
        } else {
            kernel.enqueue(.setScopeTrack(-1))
        }
    }

    private func ensureSelectedClipMatchesTrack() {
        guard let track = selectedTrack else { selectedClipID = nil; return }
        if let cid = selectedClipID, track.clips.contains(where: { $0.id == cid }) { return }
        selectedClipID = track.clips.first?.id
    }

    public func syncAllToKernel(reloadSamples: Bool) {
        for slot in 0..<StudioProjectDocument.maxTrackCount {
            if slot < project.tracks.count {
                let track = project.tracks[slot]
                kernel.enqueue(.configureTrack(slot: slot, kind: track.kind))
                syncTrackMixer(slot: slot, mixer: track.mixer)
                switch track.instrument {
                case let .synth(cfg):
                    syncSynthParameters(slot: slot, cfg: cfg)
                case let .drums(kit):
                    syncDrumKitParameters(slot: slot, kit: kit, reloadSamples: reloadSamples)
                }
            } else {
                kernel.enqueue(.configureTrack(slot: slot, kind: nil))
            }
        }
        syncMasterFX()
        syncScopeTrack()
        publishTimeline()
    }

    private func syncSynthParameters(slot: Int, cfg: SynthTrackConfig) {
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_ENGINE, value: Float(cfg.engine.rawValue)))
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_WAVEFORM, value: Float(cfg.waveform)))
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_TUNE, value: cfg.tune))
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_CUTOFF, value: cfg.cutoff))
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_RESONANCE, value: cfg.resonance))
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_ENV_MOD, value: cfg.envMod))
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_DECAY, value: cfg.decay))
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_ACCENT, value: cfg.accent))
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_ATTACK, value: cfg.attack))
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_SUSTAIN, value: cfg.sustain))
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_RELEASE, value: cfg.release))
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_SHAPE, value: cfg.shape))
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_SPREAD, value: cfg.spread))
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_MOTION, value: cfg.motion))
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_FILTER_SLOPE, value: Float(cfg.filterSlope)))
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_RESO_SCALE, value: cfg.resonanceScale))
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_WAVE_SKEW, value: cfg.waveSkew))
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_ANALOG_DRIFT, value: cfg.analogDrift))
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_FILTER_AFTER_VCA, value: cfg.filterAfterVCA ? 1 : 0))
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_LFO_RATE, value: cfg.lfoRate))
    }

    private func syncDrumKitParameters(slot: Int, kit: UnifiedDrumKit, reloadSamples: Bool) {
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_DRUM_ACCENT_DEPTH, value: kit.globalAccentDepth))
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_DRUM_FLAM_TIME, value: kit.flamTime))
        for (idx, pad) in kit.pads.enumerated() where idx < UnifiedDrumKit.maxPadCount {
            syncDrumPadParameters(slot: slot, padIndex: idx, pad: pad)
            if reloadSamples {
                loadPadAudioSource(slot: slot, padIndex: idx, source: pad.source)
            }
        }
    }

    private func syncDrumPadParameters(slot: Int, padIndex: Int, pad: DrumPadConfig) {
        let isLinn: Float = { if case .linnPROM = pad.source { return 1 }; return 0 }()
        kernel.enqueue(.setPadParam(slot: slot, pad: padIndex, param: RB_STUDIO_PAD_SOURCE_MODE, value: isLinn))
        kernel.enqueue(.setPadParam(slot: slot, pad: padIndex, param: RB_STUDIO_PAD_LEVEL, value: pad.level))
        kernel.enqueue(.setPadParam(slot: slot, pad: padIndex, param: RB_STUDIO_PAD_PAN, value: pad.pan))
        kernel.enqueue(.setPadParam(slot: slot, pad: padIndex, param: RB_STUDIO_PAD_TUNE_SEMITONES, value: pad.tuneSemitones))
        kernel.enqueue(.setPadParam(slot: slot, pad: padIndex, param: RB_STUDIO_PAD_ATTACK, value: pad.attack))
        kernel.enqueue(.setPadParam(slot: slot, pad: padIndex, param: RB_STUDIO_PAD_DECAY, value: pad.decay))
        kernel.enqueue(.setPadParam(slot: slot, pad: padIndex, param: RB_STUDIO_PAD_FILTER_MODE, value: Float(pad.filterMode.rawValue)))
        kernel.enqueue(.setPadParam(slot: slot, pad: padIndex, param: RB_STUDIO_PAD_FILTER_CUTOFF, value: pad.filterCutoff))
        kernel.enqueue(.setPadParam(slot: slot, pad: padIndex, param: RB_STUDIO_PAD_FILTER_RESONANCE, value: pad.filterResonance))
        kernel.enqueue(.setPadParam(slot: slot, pad: padIndex, param: RB_STUDIO_PAD_DRIVE, value: pad.drive))
        kernel.enqueue(.setPadParam(slot: slot, pad: padIndex, param: RB_STUDIO_PAD_SNAPPY, value: pad.snappy))
        kernel.enqueue(.setPadParam(slot: slot, pad: padIndex, param: RB_STUDIO_PAD_ACCENT_AMOUNT, value: pad.accentAmount))
        kernel.enqueue(.setPadParam(slot: slot, pad: padIndex, param: RB_STUDIO_PAD_DELAY_SEND, value: pad.delaySend))
        kernel.enqueue(.setPadParam(slot: slot, pad: padIndex, param: RB_STUDIO_PAD_CHOKE_GROUP, value: Float(pad.chokeGroup)))
        kernel.enqueue(.setPadParam(slot: slot, pad: padIndex, param: RB_STUDIO_PAD_MUTED, value: pad.muted ? 1 : 0))
        kernel.enqueue(.setPadParam(slot: slot, pad: padIndex, param: RB_STUDIO_PAD_SOLOED, value: pad.soloed ? 1 : 0))
    }

    private func syncTrackMixer(slot: Int, mixer: StudioTrackMixer) {
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_VOLUME, value: mixer.volume))
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_PAN, value: mixer.pan))
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_MUTED, value: mixer.muted ? 1 : 0))
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_SOLOED, value: mixer.soloed ? 1 : 0))
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_DELAY_SEND, value: mixer.delaySend))
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_DIST_ON, value: mixer.distOn ? 1 : 0))
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_DIST_AMOUNT, value: mixer.distAmount))
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_PCF_ON, value: mixer.pcfOn ? 1 : 0))
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_PCF_AMOUNT, value: mixer.pcfAmount))
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_COMP_ON, value: mixer.compOn ? 1 : 0))
        kernel.enqueue(.setTrackParam(slot: slot, param: RB_STUDIO_PARAM_COMP_AMOUNT, value: mixer.compAmount))
    }

    private func syncMasterFX() {
        let fx = project.masterFX
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_BPM, value: Float(project.tempo)))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_SHUFFLE, value: project.shuffle))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_VOLUME, value: fx.masterVolume))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_DIST_MASTER_ON, value: fx.masterDistOn ? 1 : 0))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_PCF_MASTER_ON, value: fx.masterPcfOn ? 1 : 0))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_COMP_ON, value: fx.masterCompOn ? 1 : 0))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_PEAK_PROTECTION, value: fx.peakProtection))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_PCF_ENABLED, value: fx.pcfEnabled ? 1 : 0))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_PCF_PATTERN, value: Float(fx.pcfPattern)))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_PCF_IS_BP, value: fx.pcfIsBP ? 1 : 0))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_PCF_FREQ, value: fx.pcfFreq))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_PCF_Q, value: fx.pcfQ))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_PCF_AMT, value: fx.pcfAmt))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_PCF_DEC, value: fx.pcfDec))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_PCF_MODE, value: fx.pcfConfiguration.mode == .custom ? 1 : 0))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_CUSTOM_PCF_FREQ, value: fx.pcfConfiguration.frequency))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_CUSTOM_PCF_Q, value: fx.pcfConfiguration.resonance))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_CUSTOM_PCF_AMT, value: fx.pcfConfiguration.amount))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_CUSTOM_PCF_SMOOTH, value: fx.pcfConfiguration.smoothing))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_CUSTOM_PCF_MAX_OPEN, value: fx.pcfConfiguration.maximumOpening))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_CUSTOM_PCF_MAX_Q, value: fx.pcfConfiguration.maximumResonance))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_CUSTOM_PCF_BP, value: fx.pcfConfiguration.bandpass ? 1 : 0))
        kernel.enqueue(.setPCFSteps(fx.pcfConfiguration.steps))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_DIST_ENABLED, value: fx.distEnabled ? 1 : 0))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_DIST_AMOUNT, value: fx.distAmount))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_DIST_SHAPE, value: fx.distShape))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_DELAY_ENABLED, value: fx.delayEnabled ? 1 : 0))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_DELAY_STEPS, value: Float(fx.delaySteps)))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_DELAY_TRIPLET, value: fx.delayIsTriplet ? 1 : 0))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_DELAY_FEEDBACK, value: fx.delayFeedback))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_DELAY_PAN, value: fx.delayPan))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_COMP_ENABLED, value: fx.compEnabled ? 1 : 0))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_COMP_RATIO, value: fx.compRatio))
        kernel.enqueue(.setMasterParam(param: RB_STUDIO_MASTER_COMP_THRESHOLD, value: fx.compThreshold))
    }

    private func loadPadAudioSource(slot: Int, padIndex: Int, source: DrumPadSource) {
        // Ensure track slot is configured in C++ before staging sample pointers
        kernel.enqueue(.configureTrack(slot: slot, kind: .drums))
        switch source {
        case let .linnPROM(era, socket, chipID):
            let chipIdx: Int = chipID.flatMap { id in
                id.withCString { Int(redbird_linn_chip_index_by_id($0)) }
            } ?? -1
            kernel.setPadLinnPROM(slot: slot, pad: padIndex, era: era, socket: socket, chipIndex: chipIdx)
        case let .factorySample(sampleID):
            if let url = bundledSampleURLs[sampleID], let decoded = decodePCM(cacheKey: "factory:\(sampleID)", url: url, normalizeQuietPeak: true) {
                kernel.loadPadSample(slot: slot, pad: padIndex, pcm: decoded.samples, sourceSampleRate: decoded.rate)
            }
        case let .builtinPackSample(packID, sampleID):
            let urls: [Int: URL]
            if let cached = packURLCache[packID] {
                urls = cached
            } else if let preset = BuiltinModCatalog.preset(id: packID),
                      let loaded = try? preset.sampleURLs(fallback: bundledSampleURLs) {
                packURLCache[packID] = loaded
                urls = loaded
            } else {
                urls = bundledSampleURLs
            }
            if let url = urls[sampleID] ?? bundledSampleURLs[sampleID],
               let decoded = decodePCM(cacheKey: "pack:\(packID):\(sampleID)", url: url, normalizeQuietPeak: true) {
                kernel.loadPadSample(slot: slot, pad: padIndex, pcm: decoded.samples, sourceSampleRate: decoded.rate)
            }
        case let .userKitSample(kitID, sampleID):
            if let uuid = UserDrumKits.uuid(for: kitID),
               let pkgURL = try? UserDrumKits.packageURL(for: uuid),
               let (_, samples) = try? UserDrumKits.read(from: pkgURL),
               let url = samples[sampleID] ?? bundledSampleURLs[sampleID],
               let decoded = decodePCM(cacheKey: "userkit:\(kitID):\(sampleID)", url: url, normalizeQuietPeak: true) {
                kernel.loadPadSample(slot: slot, pad: padIndex, pcm: decoded.samples, sourceSampleRate: decoded.rate)
            }
        case let .audioFile(path):
            let url = URL(fileURLWithPath: path)
            if let decoded = decodePCM(cacheKey: "file:\(path)", url: url, normalizeQuietPeak: false) {
                kernel.loadPadSample(slot: slot, pad: padIndex, pcm: decoded.samples, sourceSampleRate: decoded.rate)
            }
        }
    }

    private func decodePCM(cacheKey: String, url: URL, normalizeQuietPeak: Bool = false) -> (samples: [Float], rate: Double)? {
        if let cached = pcmCache[cacheKey] { return cached }
        if let file = try? AVAudioFile(forReading: url) {
            let format = file.processingFormat
            let frameCount = AVAudioFrameCount(max(1, min(file.length, 44100 * 10)))
            if let buf = try? readSamplePCM(from: file, frameCount: frameCount),
               let ch = buf.floatChannelData {
                let count = Int(buf.frameLength)
                let channels = Int(format.channelCount)
                var mono = [Float](repeating: 0, count: count)
                var peak: Float = 0
                if channels <= 1 {
                    for i in 0..<count {
                        let s = ch[0][i]
                        mono[i] = s
                        let a = abs(s)
                        if a > peak { peak = a }
                    }
                } else {
                    let scale = 1.0 / Float(channels)
                    for i in 0..<count {
                        var sum: Float = 0
                        for c in 0..<channels { sum += ch[c][i] }
                        let s = sum * scale
                        mono[i] = s
                        let a = abs(s)
                        if a > peak { peak = a }
                    }
                }
                // Original ReBirth 808 Snare & Conga AIFFs sit 8–14 dB below full scale (compensated
                // by per-instrument SD_SCALE in OpenRB). Bring quiet kit samples up to balanced -1.4 dBFS.
                if normalizeQuietPeak, peak > 0.01, peak < 0.72 {
                    let boost = min(4.0, 0.85 / peak)
                    for i in 0..<count { mono[i] *= boost }
                }
                let result = (mono, format.sampleRate)
                pcmCache[cacheKey] = result
                return result
            }
        }
        return nil
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
