import Foundation
import AVFoundation
import AudioToolbox
import CoreAudio
import RealtimeSupport
import Combine
import Darwin
import RedbirdCore

public final class SequencerClock: ObservableObject {
    public var stepIndex = 0
    @Published public var isPlaying = false
    @Published public var bpm: Double = 140
    @Published public var shuffle: Float = 0
    @Published public var songBar: Int = 1
}
public final class VUMeterState: ObservableObject {
    @Published public var levelL: Float = 0
    @Published public var levelR: Float = 0
    @Published public var clipL = false
    @Published public var clipR = false
}

/// UI/AVAudioEngine host. The callback captures only its prepared adapter.
@MainActor public final class AudioEngine: ObservableObject {
    var onLiveReset: (() -> Void)?
    @Published public var isRecording = false {
        didSet {
            guard oldValue != isRecording else { return }
            if isRecording {
                recordingError = nil
                midiRecording.begin()
            } else { midiRecording.finishAll() }
            controller.setRecordingArmed(isRecording)
            publishPatterns()
        }
    }
    @Published public var recordingError: String?
    lazy var midiRecording = MIDIRecordingSession(engine: self)
    @Published var showsAudioExport = false
    @Published var showsDrumKitEditor = false
    @Published var documentTitle = "Untitled song"
    var documentURL: URL?
    private var settingsSubscription: AnyCancellable?
    weak var settingsStore: SettingsStore?
    let engineTrimsSubject = CurrentValueSubject<[Float], Never>(Array(repeating: 0, count: 6))
    var appliedSettings: SettingsProfile?
    weak var audioUnitHost: RackAudioUnit?
    var suppressAUParameterFeedback = false
    private let engine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private var adapter: AudioBufferAdapter?
    @Published private var kernel: RenderKernel
    var synthScopeSource: RenderKernel { kernel }
    @Published public private(set) var soundEngineBackend: SoundEngineBackend
    public private(set) var controller: EngineController
    @Published public private(set) var outputSampleRate: Double = 44100
    public let clock = SequencerClock()
    public let vuMeter = VUMeterState()
    public let playbackIndicators = (0..<4).map { _ in PlaybackIndicator() }
    private let playbackTimeline = PlaybackTimeline()
    private var pollCount=0
    let mixerState = MixerState()
    let songState = SongState()
    let automationState: SongAutomationState
    var automationFeedbackBindings: [RackParameterBinding] = []
    public let synth1State = TB303State(unitId: 1), synth2State = TB303State(unitId: 2)
    public let tr808State = TR808State(), tr909State = TR909State()
    public let fxState = MasterFXState()
    public let soloState = RackSoloState()
    @Published public private(set) var preparationError: String?
    var isUpdatingFXRouting = false
    var automationWasPlaying = false
    private var meterTimer: Timer?
    var cancellables = Set<AnyCancellable>()
    private(set) var outputBufferFrames: UInt32?
    private var presentationLatency: TimeInterval = 0
    private var sampleRate: Double = 44100
    var presetSampleURLs: [Int: URL] { sampleLibrary?.sourceURLs ?? audioUnitHost?.currentSampleURLs ?? [:] }
    private(set) var sampleLibrary: PreparedSampleLibrary?
    @Published var loadedModIDs: [String?] = [nil, nil]
    @Published var isLoadingBuiltinMod = false
    private var patternRevision: UInt64 = 0
    var onPCFConfigurationChanged: ((PCFConfiguration) -> Void)?
    private var lastTelemetry: EngineTelemetry?
    private let pollingEnabled: Bool
    public init(startDevice: Bool = true, startPolling: Bool = true, sampleURLs: [Int: URL]? = nil, backend: SoundEngineBackend = .cxxDirect, settings: SettingsStore? = nil, audioUnit: RackAudioUnit? = nil, preparedSamples: PreparedSampleLibrary? = nil) {
        let initialKernel = audioUnit?.kernel ?? RenderKernel(backend:backend)
        audioUnitHost = audioUnit
        settingsStore = settings
        kernel = initialKernel;soundEngineBackend = backend
        pollingEnabled = startPolling
        controller = EngineController(mailbox: initialKernel.mailbox)
        automationState = SongAutomationState(session: audioUnit?.automationSession ?? AutomationHostSession(runtime: initialKernel.automationRuntime))
        if let audioUnit {
            controller.parameterSink = { _, _ in }
            controller.mixerSink = { _ in true }
            mixerState.configuration=audioUnit.currentSong().mixerConfiguration
            songState.load(audioUnit.currentSong().arrangement ?? SongArrangement())
            controller.songSink = { _ in true }
            controller.rackSink = { [weak audioUnit] rack in audioUnit?.publishEditorRack(&rack) ?? false }
        }
        controller.onLiveOverflow = { [weak self] in self?.stopPlayback() }
        if startDevice {
            if let output = AudioOutputDevices.resolve(uid: AudioOutputState.shared.savedUID, devices: AudioOutputDevices.list(), defaultID: AudioOutputDevices.defaultID) {
                do { try AudioOutputDevices.select(output.id, unit: engine.outputNode.audioUnit) }
                catch { AudioOutputState.shared.report(error.localizedDescription) }
            }
            let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
            if rate.isFinite && rate > 0 { sampleRate = rate }
        }
        if audioUnit == nil { do {
            let samples = try preparedSamples ?? prepareSamples(urls: sampleURLs ?? DrumSampleManager.bundledURLs())
            try kernel.prepare(configuration: .init(sampleRate: sampleRate, maxFrames: 1024), samples: samples)
            sampleLibrary = samples
            adapter = AudioBufferAdapter(kernel: kernel, maximumFrames: 1024)
        } catch { preparationError = error.localizedDescription } }
        outputSampleRate = initialKernel.preparedSampleRate
        synth2State.waveform = .square; synth2State.cutoff = 0.42; synth2State.resonance = 0.65
        prepareAutomationFeedbackBindings()
        bindMixer(); bindSong(); bindStates(); setupFXRoutingMutualExclusion(); if audioUnit == nil { publishPatterns() }
        if let settings {
            settingsSubscription = settings.$profile.filter(\.isValid).sink { [weak self] in self?.applySettings($0) }
        }
        if startPolling { startMeterPolling() }
        if startDevice && preparationError == nil { setupAudioPipeline() }
        if startDevice { AudioOutputState.shared.attach(self) }
        if startDevice, let settings { MIDIManager.shared.attach(engine: self, store: settings) }
    }
    deinit {
        meterTimer?.invalidate()
        adapter?.close()
        engine.stop()
        adapter?.waitForCallbacks()
        if let sourceNode { engine.detach(sourceNode) }
    }
    public func engineTrim(_ kind: SynthEngineKind) -> Float {
        let trims = engineTrimsSubject.value
        guard trims.indices.contains(kind.rawValue) else { return 0 }
        return trims[kind.rawValue]
    }
    public func setEngineTrim(_ kind: SynthEngineKind, db: Float) {
        guard db.isFinite else { return }
        let clamped = max(-12, min(12, db))
        let index = kind.rawValue
        var current = engineTrimsSubject.value
        guard current.indices.contains(index) else { return }
        if current[index] != clamped {
            current[index] = clamped
            engineTrimsSubject.send(current)
        }
        controller.setParameter(ParameterID.engineTrimIDs[index], value: clamped)
        if let settingsStore, settingsStore.profile.engineTrims.indices.contains(index) {
            if settingsStore.profile.engineTrims[index] != clamped {
                settingsStore.profile.engineTrims[index] = clamped
            }
        }
    }
    func applySettings(_ profile: SettingsProfile) {
        guard profile.isValid else { return }
        publishUnitTrims(profile)
        if appliedSettings?.bassRanges != profile.bassRanges {
            let ids: [[ParameterID]] = [[.s1Tune, .s1Cutoff, .s1Resonance, .s1EnvMod, .s1Decay, .s1Accent], [.s2Tune, .s2Cutoff, .s2Resonance, .s2EnvMod, .s2Decay, .s2Accent]]
            for (unit,state) in [synth1State,synth2State].enumerated() {
                let ranges = state.effectiveEngineKind == .tb303 ? profile.bassRanges : Array(repeating:NormalizedControlRange(),count:6)
                for i in 0..<6 { controller.parameterLimits[ids[unit][i]] = ranges[i] }
                state.controlRanges = ranges
                state.tune=ranges[0].clamp(state.tune);state.cutoff=ranges[1].clamp(state.cutoff);state.resonance=ranges[2].clamp(state.resonance)
                state.envMod=ranges[3].clamp(state.envMod);state.decay=ranges[4].clamp(state.decay);state.accent=ranges[5].clamp(state.accent)
            }
        }
        appliedSettings = profile
    }
    private func publishUnitTrims(_ profile: SettingsProfile, replacingOwner: Bool = false) {
        let ids: [ParameterID] = [.trim303One, .trim303Two, .trim808, .trim909]
        for i in ids.indices where replacingOwner || appliedSettings?.unitTrims[i] != profile.unitTrims[i] {
            controller.setParameter(ids[i], value: profile.unitTrims[i])
        }
        let engineIDs = ParameterID.engineTrimIDs
        for i in engineIDs.indices where replacingOwner || appliedSettings?.engineTrims[i] != profile.engineTrims[i] {
            controller.setParameter(engineIDs[i], value: profile.engineTrims[i])
        }
        if replacingOwner || appliedSettings?.peakProtection != profile.peakProtection {
            controller.setParameter(.peakProtection, value: profile.peakProtection)
        }
        for i in 0..<6 {
            if replacingOwner || appliedSettings?.synthFilterSlopes[i] != profile.synthFilterSlopes[i] {
                controller.setParameter(ParameterID.filterSlopeIDs[i], value: Float(profile.synthFilterSlopes[i]))
            }
            if replacingOwner || appliedSettings?.synthResonanceScales[i] != profile.synthResonanceScales[i] {
                controller.setParameter(ParameterID.resonanceScaleIDs[i], value: profile.synthResonanceScales[i])
            }
            let character = profile.synthCharacters[i]
            let previous = appliedSettings?.synthCharacters[i]
            if replacingOwner || previous?.waveSkew != character.waveSkew {
                controller.setParameter(ParameterID.waveSkewIDs[i], value: character.waveSkew)
            }
            if replacingOwner || previous?.analogDrift != character.analogDrift {
                controller.setParameter(ParameterID.analogDriftIDs[i], value: character.analogDrift)
            }
            if replacingOwner || previous?.filterAfterVCA != character.filterAfterVCA {
                controller.setParameter(ParameterID.filterOrderIDs[i], value: character.filterAfterVCA ? 1 : 0)
            }
            if let rate = SynthEngineKind(rawValue: i)?.lfoRateParameter,
               replacingOwner || previous?.lfoRate != character.lfoRate {
                controller.setParameter(rate, value: character.lfoRate)
            }
        }
        if engineTrimsSubject.value != profile.engineTrims {
            engineTrimsSubject.send(profile.engineTrims)
        }
    }
    private func bindStates() {
        soloState.$mask.removeDuplicates().sink { [weak self] mask in
            guard let self else { return }
            if let audioUnitHost = self.audioUnitHost { audioUnitHost.setSoloMask(mask) }
            else { self.controller.setSoloMask(mask) }
        }.store(in: &cancellables)
        // Initial publisher values hydrate the fresh owner before temporary
        // active-engine edit limits are installed. Stored sounds stay intact.
        synth1State.$tune.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.s1Tune, value: v) }.store(in: &cancellables)
        synth1State.$cutoff.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.s1Cutoff, value: v) }.store(in: &cancellables)
        synth1State.$resonance.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.s1Resonance, value: v) }.store(in: &cancellables)
        synth1State.$envMod.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.s1EnvMod, value: v) }.store(in: &cancellables)
        synth1State.$decay.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.s1Decay, value: v) }.store(in: &cancellables)
        synth1State.$accent.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.s1Accent, value: v) }.store(in: &cancellables)
        synth1State.$waveform.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.s1Waveform, value: v == .square ? 1 : 0) }.store(in: &cancellables)
        synth1State.$volume.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.s1Volume, value: v) }.store(in: &cancellables)
        synth1State.$pan.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.s1Pan, value: v) }.store(in: &cancellables)
        synth1State.$delaySend.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.s1DelaySend, value: v) }.store(in: &cancellables)
        synth1State.$isMixOn.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.s1IsMixOn, value: v ? 1 : 0) }.store(in: &cancellables)
        synth1State.$distOn.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.s1DistOn, value: v ? 1 : 0) }.store(in: &cancellables)
        synth1State.$pcfOn.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.s1PcfOn, value: v ? 1 : 0) }.store(in: &cancellables)
        synth1State.$compOn.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.s1CompOn, value: v ? 1 : 0) }.store(in: &cancellables)
        synth2State.$tune.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.s2Tune, value: v) }.store(in: &cancellables)
        synth2State.$cutoff.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.s2Cutoff, value: v) }.store(in: &cancellables)
        synth2State.$resonance.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.s2Resonance, value: v) }.store(in: &cancellables)
        synth2State.$envMod.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.s2EnvMod, value: v) }.store(in: &cancellables)
        synth2State.$decay.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.s2Decay, value: v) }.store(in: &cancellables)
        synth2State.$accent.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.s2Accent, value: v) }.store(in: &cancellables)
        synth2State.$waveform.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.s2Waveform, value: v == .square ? 1 : 0) }.store(in: &cancellables)
        synth2State.$volume.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.s2Volume, value: v) }.store(in: &cancellables)
        synth2State.$pan.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.s2Pan, value: v) }.store(in: &cancellables)
        synth2State.$delaySend.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.s2DelaySend, value: v) }.store(in: &cancellables)
        synth2State.$isMixOn.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.s2IsMixOn, value: v ? 1 : 0) }.store(in: &cancellables)
        synth2State.$distOn.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.s2DistOn, value: v ? 1 : 0) }.store(in: &cancellables)
        synth2State.$pcfOn.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.s2PcfOn, value: v ? 1 : 0) }.store(in: &cancellables)
        synth2State.$compOn.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.s2CompOn, value: v ? 1 : 0) }.store(in: &cancellables)
        tr808State.$ltIsConga.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8LtIsConga, value: v ? 1 : 0) }.store(in: &cancellables)
        tr808State.$mtIsConga.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8MtIsConga, value: v ? 1 : 0) }.store(in: &cancellables)
        tr808State.$htIsConga.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8HtIsConga, value: v ? 1 : 0) }.store(in: &cancellables)
        tr808State.$rsIsClaves.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8RsIsClaves, value: v ? 1 : 0) }.store(in: &cancellables)
        tr808State.$cpIsMaracas.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8CpIsMaracas, value: v ? 1 : 0) }.store(in: &cancellables)
        tr808State.$accentLevel.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8AccentLevel, value: v) }.store(in: &cancellables)
        tr808State.$bdTone.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8BdTone, value: v) }.store(in: &cancellables)
        tr808State.$bdDecay.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8BdDecay, value: v) }.store(in: &cancellables)
        tr808State.$bdLevel.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8BdLevel, value: v) }.store(in: &cancellables)
        tr808State.$sdTune.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8SdTune, value: v) }.store(in: &cancellables)
        tr808State.$sdSnappy.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8SdSnappy, value: v) }.store(in: &cancellables)
        tr808State.$sdLevel.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8SdLevel, value: v) }.store(in: &cancellables)
        tr808State.$ltTune.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8LtTune, value: v) }.store(in: &cancellables)
        tr808State.$ltLevel.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8LtLevel, value: v) }.store(in: &cancellables)
        tr808State.$mtTune.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8MtTune, value: v) }.store(in: &cancellables)
        tr808State.$mtLevel.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8MtLevel, value: v) }.store(in: &cancellables)
        tr808State.$htTune.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8HtTune, value: v) }.store(in: &cancellables)
        tr808State.$htLevel.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8HtLevel, value: v) }.store(in: &cancellables)
        tr808State.$rsLevel.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8RsLevel, value: v) }.store(in: &cancellables)
        tr808State.$cpLevel.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8CpLevel, value: v) }.store(in: &cancellables)
        tr808State.$cbLevel.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8CbLevel, value: v) }.store(in: &cancellables)
        tr808State.$cyTone.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8CyTone, value: v) }.store(in: &cancellables)
        tr808State.$cyDecay.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8CyDecay, value: v) }.store(in: &cancellables)
        tr808State.$cyLevel.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8CyLevel, value: v) }.store(in: &cancellables)
        tr808State.$ohDecay.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8OhDecay, value: v) }.store(in: &cancellables)
        tr808State.$ohLevel.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8OhLevel, value: v) }.store(in: &cancellables)
        tr808State.$chLevel.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8ChLevel, value: v) }.store(in: &cancellables)
        tr808State.$volume.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8Volume, value: v) }.store(in: &cancellables)
        tr808State.$pan.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8Pan, value: v) }.store(in: &cancellables)
        tr808State.$delaySend.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8DelaySend, value: v) }.store(in: &cancellables)
        tr808State.$isMixOn.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8IsMixOn, value: v ? 1 : 0) }.store(in: &cancellables)
        tr808State.$distOn.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8DistOn, value: v ? 1 : 0) }.store(in: &cancellables)
        tr808State.$pcfOn.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8PcfOn, value: v ? 1 : 0) }.store(in: &cancellables)
        tr808State.$compOn.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d8CompOn, value: v ? 1 : 0) }.store(in: &cancellables)
        tr909State.$accentLevel.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9AccentLevel, value: v) }.store(in: &cancellables)
        tr909State.$flamTime.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9FlamTime, value: v) }.store(in: &cancellables)
        tr909State.$bdtune.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9Bdtune, value: v) }.store(in: &cancellables)
        tr909State.$bdAttack.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9BdAttack, value: v) }.store(in: &cancellables)
        tr909State.$bdDecay.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9BdDecay, value: v) }.store(in: &cancellables)
        tr909State.$bdLevel.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9BdLevel, value: v) }.store(in: &cancellables)
        tr909State.$sdTune.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9SdTune, value: v) }.store(in: &cancellables)
        tr909State.$sdTone.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9SdTone, value: v) }.store(in: &cancellables)
        tr909State.$sdSnappy.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9SdSnappy, value: v) }.store(in: &cancellables)
        tr909State.$sdLevel.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9SdLevel, value: v) }.store(in: &cancellables)
        tr909State.$ltTune.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9LtTune, value: v) }.store(in: &cancellables)
        tr909State.$ltDecay.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9LtDecay, value: v) }.store(in: &cancellables)
        tr909State.$ltLevel.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9LtLevel, value: v) }.store(in: &cancellables)
        tr909State.$mtTune.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9MtTune, value: v) }.store(in: &cancellables)
        tr909State.$mtDecay.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9MtDecay, value: v) }.store(in: &cancellables)
        tr909State.$mtLevel.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9MtLevel, value: v) }.store(in: &cancellables)
        tr909State.$htTune.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9HtTune, value: v) }.store(in: &cancellables)
        tr909State.$htDecay.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9HtDecay, value: v) }.store(in: &cancellables)
        tr909State.$htLevel.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9HtLevel, value: v) }.store(in: &cancellables)
        tr909State.$rsLevel.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9RsLevel, value: v) }.store(in: &cancellables)
        tr909State.$cpLevel.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9CpLevel, value: v) }.store(in: &cancellables)
        tr909State.$chDecay.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9ChDecay, value: v) }.store(in: &cancellables)
        tr909State.$ohDecay.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9OhDecay, value: v) }.store(in: &cancellables)
        tr909State.$hhLevel.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9HhLevel, value: v) }.store(in: &cancellables)
        tr909State.$ccTune.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9CcTune, value: v) }.store(in: &cancellables)
        tr909State.$ccLevel.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9CcLevel, value: v) }.store(in: &cancellables)
        tr909State.$rcTune.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9RcTune, value: v) }.store(in: &cancellables)
        tr909State.$rcLevel.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9RcLevel, value: v) }.store(in: &cancellables)
        tr909State.$volume.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9Volume, value: v) }.store(in: &cancellables)
        tr909State.$pan.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9Pan, value: v) }.store(in: &cancellables)
        tr909State.$delaySend.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9DelaySend, value: v) }.store(in: &cancellables)
        tr909State.$isMixOn.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9IsMixOn, value: v ? 1 : 0) }.store(in: &cancellables)
        tr909State.$distOn.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9DistOn, value: v ? 1 : 0) }.store(in: &cancellables)
        tr909State.$pcfOn.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9PcfOn, value: v ? 1 : 0) }.store(in: &cancellables)
        tr909State.$compOn.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.d9CompOn, value: v ? 1 : 0) }.store(in: &cancellables)
        tr909State.$engineKind.removeDuplicates().sink { [weak self] kind in
            guard let self else { return }
            if kind.isLinn { LinnDrumCatalog.preburnPatch(self.tr909State.linnDrumPatch) }
            self.controller.setParameter(.d9Engine, value: Float(kind.rawValue))
        }.store(in: &cancellables)
        var previousLinnPans: [Float]?
        tr909State.$linnPans.removeDuplicates().sink { [weak self] pans in
            guard let self else { return }
            for i in 0..<min(pans.count, ParameterID.linnPanIDs.count) where previousLinnPans?[i] != pans[i] {
                self.controller.setParameter(ParameterID.linnPanIDs[i], value: pans[i])
            }
            previousLinnPans = pans
        }.store(in: &cancellables)
        var previousLinnExtraTunes: [Float]?
        tr909State.$linnExtraTunes.removeDuplicates().sink { [weak self] tunes in
            guard let self else { return }
            for i in 0..<min(tunes.count, ParameterID.linnExtraTuneIDs.count) where previousLinnExtraTunes?[i] != tunes[i] {
                self.controller.setParameter(ParameterID.linnExtraTuneIDs[i], value: tunes[i])
            }
            previousLinnExtraTunes = tunes
        }.store(in: &cancellables)
        var previousLinnChips: [String?]?
        tr909State.$linnChipIDs.removeDuplicates().sink { [weak self] chips in
            guard let self else { return }
            let era = self.tr909State.engineKind.eraIndex
            for i in 0..<min(chips.count, ParameterID.linnChipIDs.count) where previousLinnChips?[i] != chips[i] {
                if let socket = LinnDrumSocket(rawValue: i) {
                    LinnDrumCatalog.preburnChip(era: era, socket: socket, chipID: chips[i])
                }
                self.controller.setParameter(ParameterID.linnChipIDs[i], value: LinnDrumCatalog.parameterValue(forChipID: chips[i]))
            }
            previousLinnChips = chips
        }.store(in: &cancellables)
        fxState.$masterVolume.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.fxMasterVolume, value: v) }.store(in: &cancellables)
        fxState.$masterCompOn.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.fxMasterCompOn, value: v ? 1 : 0) }.store(in: &cancellables)
        var previousPCF: PCFConfiguration?
        fxState.$pcfConfiguration.removeDuplicates().sink { [weak self] configuration in
            guard let self, configuration.isValid else { return }
            for id in ParameterID.customPCFIDs where previousPCF?.parameterValue(id) != configuration.parameterValue(id) {
                self.controller.setParameter(id, value: configuration.parameterValue(id))
            }
            if let previousPCF, previousPCF.steps != configuration.steps { self.controller.publishPCF(configuration) }
            let changed = previousPCF != nil
            previousPCF = configuration
            if changed && !self.suppressAUParameterFeedback { self.onPCFConfigurationChanged?(configuration) }
        }.store(in: &cancellables)
        fxState.$pcfOn.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.fxPcfOn, value: v ? 1 : 0) }.store(in: &cancellables)
        fxState.$pcfPattern.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.fxPcfPattern, value: Float(v)) }.store(in: &cancellables)
        fxState.$pcfIsBP.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.fxPcfIsBP, value: v ? 1 : 0) }.store(in: &cancellables)
        fxState.$pcfFreq.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.fxPcfFreq, value: v) }.store(in: &cancellables)
        fxState.$pcfQ.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.fxPcfQ, value: v) }.store(in: &cancellables)
        fxState.$pcfAmt.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.fxPcfAmt, value: v) }.store(in: &cancellables)
        fxState.$pcfDec.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.fxPcfDec, value: v) }.store(in: &cancellables)
        fxState.$delayOn.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.fxDelayOn, value: v ? 1 : 0) }.store(in: &cancellables)
        fxState.$delaySteps.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.fxDelaySteps, value: Float(v)) }.store(in: &cancellables)
        fxState.$delayIsTriplet.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.fxDelayIsTriplet, value: v ? 1 : 0) }.store(in: &cancellables)
        fxState.$delayFeedback.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.fxDelayFeedback, value: v) }.store(in: &cancellables)
        fxState.$delayPan.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.fxDelayPan, value: v) }.store(in: &cancellables)
        fxState.$distOn.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.fxDistOn, value: v ? 1 : 0) }.store(in: &cancellables)
        fxState.$distAmount.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.fxDistAmount, value: v) }.store(in: &cancellables)
        fxState.$distShape.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.fxDistShape, value: v) }.store(in: &cancellables)
        fxState.$compOn.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.fxCompOn, value: v ? 1 : 0) }.store(in: &cancellables)
        fxState.$compRatio.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.fxCompRatio, value: v) }.store(in: &cancellables)
        fxState.$compThres.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.fxCompThres, value: v) }.store(in: &cancellables)
        clock.$bpm.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.tempo, value: Float(v)) }.store(in: &cancellables)
        clock.$shuffle.removeDuplicates().sink { [weak self] v in self?.controller.setParameter(.shuffle, value: v) }.store(in: &cancellables)
        synth1State.onSelectionChanged = { [weak self] in
            guard let self else { return }
            self.midiRecording.finishAll()
            self.publishEditedPattern(unit: .tb303One, slots: [])
        }
        synth1State.onPatternSlotsChanged = { [weak self] slots in
            guard let self else { return }
            self.midiRecording.patternModesChanged(unit: 0, slots: slots)
            self.publishEditedPattern(unit: .tb303One, slots: slots)
        }
        synth2State.onSelectionChanged = { [weak self] in
            guard let self else { return }
            self.midiRecording.finishAll()
            self.publishEditedPattern(unit: .tb303Two, slots: [])
        }
        synth2State.onPatternSlotsChanged = { [weak self] slots in
            guard let self else { return }
            self.midiRecording.patternModesChanged(unit: 1, slots: slots)
            self.publishEditedPattern(unit: .tb303Two, slots: slots)
        }
        tr808State.onSelectionChanged = { [weak self] in
            guard let self else { return }
            self.midiRecording.finishAll()
            self.publishEditedPattern(unit: .tr808, slots: [])
        }
        tr808State.onPatternSlotsChanged = { [weak self] slots in self?.publishEditedPattern(unit: .tr808, slots: slots) }
        tr909State.onSelectionChanged = { [weak self] in
            guard let self else { return }
            self.midiRecording.finishAll()
            self.publishEditedPattern(unit: .tr909, slots: [])
        }
        tr909State.onPatternSlotsChanged = { [weak self] slots in self?.publishEditedPattern(unit: .tr909, slots: slots) }
        NotificationCenter.default.publisher(for: .AVAudioEngineConfigurationChange, object: engine)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.sourceNode != nil else { return }
                    self.refreshPresentationLatency()
                    AudioOutputState.shared.refresh()
                    let format = self.engine.outputNode.outputFormat(forBus: 0)
                    guard !self.engine.isRunning || format.sampleRate != self.sampleRate else { return }
                    do { try self.reconfigure(sampleRate: format.sampleRate) }
                    catch { self.stopPlayback(); self.preparationError = error.localizedDescription }
                }
            }.store(in: &cancellables)
        bindSynthEngines()
    }
    private func setupFXRoutingMutualExclusion() {
        // Compressor mutual exclusion: Only one section or Master can have Compressor activated (Manual p. 66)
        synth1State.$compOn.dropFirst().sink { [weak self] on in
            guard let self = self, on, !self.isUpdatingFXRouting, self.mixerState.configuration == nil else { return }
            self.isUpdatingFXRouting = true
            if self.synth2State.compOn { self.synth2State.compOn = false }
            if self.tr808State.compOn { self.tr808State.compOn = false }
            if self.tr909State.compOn { self.tr909State.compOn = false }
            if self.fxState.masterCompOn { self.fxState.masterCompOn = false }
            self.isUpdatingFXRouting = false
        }.store(in: &cancellables)
        
        synth2State.$compOn.dropFirst().sink { [weak self] on in
            guard let self = self, on, !self.isUpdatingFXRouting, self.mixerState.configuration == nil else { return }
            self.isUpdatingFXRouting = true
            if self.synth1State.compOn { self.synth1State.compOn = false }
            if self.tr808State.compOn { self.tr808State.compOn = false }
            if self.tr909State.compOn { self.tr909State.compOn = false }
            if self.fxState.masterCompOn { self.fxState.masterCompOn = false }
            self.isUpdatingFXRouting = false
        }.store(in: &cancellables)
        
        tr808State.$compOn.dropFirst().sink { [weak self] on in
            guard let self = self, on, !self.isUpdatingFXRouting, self.mixerState.configuration == nil else { return }
            self.isUpdatingFXRouting = true
            if self.synth1State.compOn { self.synth1State.compOn = false }
            if self.synth2State.compOn { self.synth2State.compOn = false }
            if self.tr909State.compOn { self.tr909State.compOn = false }
            if self.fxState.masterCompOn { self.fxState.masterCompOn = false }
            self.isUpdatingFXRouting = false
        }.store(in: &cancellables)
        
        tr909State.$compOn.dropFirst().sink { [weak self] on in
            guard let self = self, on, !self.isUpdatingFXRouting, self.mixerState.configuration == nil else { return }
            self.isUpdatingFXRouting = true
            if self.synth1State.compOn { self.synth1State.compOn = false }
            if self.synth2State.compOn { self.synth2State.compOn = false }
            if self.tr808State.compOn { self.tr808State.compOn = false }
            if self.fxState.masterCompOn { self.fxState.masterCompOn = false }
            self.isUpdatingFXRouting = false
        }.store(in: &cancellables)
        
        fxState.$masterCompOn.dropFirst().sink { [weak self] on in
            guard let self = self, on, !self.isUpdatingFXRouting, self.mixerState.configuration == nil else { return }
            self.isUpdatingFXRouting = true
            if self.synth1State.compOn { self.synth1State.compOn = false }
            if self.synth2State.compOn { self.synth2State.compOn = false }
            if self.tr808State.compOn { self.tr808State.compOn = false }
            if self.tr909State.compOn { self.tr909State.compOn = false }
            self.isUpdatingFXRouting = false
        }.store(in: &cancellables)
    }
    
    private func publishEditedPattern(unit: UnitID, slots: [Int]) {
        patternRevision &+= 1
        let selected: Int
        switch unit {
        case .tb303One: selected=synth1State.activePatternIndex
        case .tb303Two: selected=synth2State.activePatternIndex
        case .tr808: selected=tr808State.activePatternIndex
        case .tr909: selected=tr909State.activePatternIndex
        }
        guard let selectedID=PatternID(bank:selected/8,slot:selected%8) else { return }
        var changes: [(PatternID,FixedPattern)] = []
        var synthChanges: [(PatternID,FixedSynthPattern)] = []
        for slot in slots where (0..<32).contains(slot) {
        var fixed: FixedPattern
        switch unit {
        case .tb303One, .tb303Two:
            let state = unit == .tb303One ? synth1State : synth2State
            guard state.patterns.indices.contains(slot) else { continue }
            let p=state.patterns[slot]
            guard let synth = try? FixedSynthPattern(pattern: p) else { return }
            synthChanges.append((PatternID(bank:slot/8,slot:slot%8)!,synth))
            fixed=FixedPattern(length:p.stepCount,triplet:p.isTriplet,revision:patternRevision)
            fixed.setSynthLength(p)
            if isRecording && p.mode == .free { fixed.storage.durationBeats = 3600 }
            fixed.engineOverride = p.engineOverride
            for index in 0..<min(64,p.steps.count) { let step=p.steps[index];fixed.setStep(index,midiNote:step.midiNoteNumber,accent:step.isAccent,slide:step.isSlide,rest:step.isRest,gate:step.gateFraction) }
        case .tr808:
            guard tr808State.patterns.indices.contains(slot) else { continue }
            let p=tr808State.patterns[slot];fixed=FixedPattern(length:p.stepCount,triplet:p.isTriplet,revision:patternRevision)
            for instrument in 0..<min(12,p.steps.count) { for index in 0..<min(64,p.steps[instrument].count) { fixed.setHit(instrument:instrument,step:index,value:p.steps[instrument][index] ? 1 : 0) } }
        case .tr909:
            guard tr909State.patterns.indices.contains(slot) else { continue }
            let p=tr909State.patterns[slot];fixed=FixedPattern(length:p.stepCount,triplet:p.isTriplet,revision:patternRevision)
            for instrument in 0..<min(12,p.steps.count) { for index in 0..<min(64,p.steps[instrument].count) { fixed.setHit(instrument:instrument,step:index,value:p.steps[instrument][index]) } }
        }
        changes.append((PatternID(bank:slot/8,slot:slot%8)!,fixed))
        }
        controller.publishEditedPatterns(unit:unit,id:selectedID,patterns:changes,synthPatterns:synthChanges)
    }
    func publishPatterns() {
        patternRevision &+= 1
        var rack = RackPatternSnapshot()
        for slot in 0..<32 {
            let id = PatternID(bank: slot / 8, slot: slot % 8)!
            for (unit, bank) in [(UnitID.tb303One, synth1State.patterns), (.tb303Two, synth2State.patterns)] {
                if slot < bank.count {
                    let p = bank[slot]; var fixed = FixedPattern(length: p.stepCount, triplet: p.isTriplet, revision: patternRevision)
                    guard let synth = try? FixedSynthPattern(pattern: p) else { return }
                    rack.setSynthPattern(synth, unit: unit, id: id)
                    fixed.setSynthLength(p)
            if isRecording && p.mode == .free { fixed.storage.durationBeats = 3600 }
            fixed.engineOverride = p.engineOverride
                    for step in 0..<min(64, p.steps.count) {
                        let s = p.steps[step]; fixed.setStep(step, midiNote: s.midiNoteNumber, accent: s.isAccent, slide: s.isSlide, rest: s.isRest, gate: s.gateFraction)
                    }
                    rack.setPattern(fixed, unit: unit, id: id)
                }
            }
            if slot < tr808State.patterns.count {
                let p = tr808State.patterns[slot]; var fixed = FixedPattern(length: p.stepCount, triplet: p.isTriplet, revision: patternRevision)
                for inst in 0..<min(12, p.steps.count) { for step in 0..<min(64, p.steps[inst].count) { fixed.setHit(instrument: inst, step: step, value: p.steps[inst][step] ? 1 : 0) } }
                rack.setPattern(fixed, unit: .tr808, id: id)
            }
            if slot < tr909State.patterns.count {
                let p = tr909State.patterns[slot]; var fixed = FixedPattern(length: p.stepCount, triplet: p.isTriplet, revision: patternRevision)
                for inst in 0..<min(12, p.steps.count) { for step in 0..<min(64, p.steps[inst].count) { fixed.setHit(instrument: inst, step: step, value: p.steps[inst][step]) } }
                rack.setPattern(fixed, unit: .tr909, id: id)
            }
        }
        for (unit, bank, slot) in [(UnitID.tb303One, synth1State.selectedBank, synth1State.selectedPatternInBank), (.tb303Two, synth2State.selectedBank, synth2State.selectedPatternInBank), (.tr808, tr808State.selectedBank, tr808State.selectedPatternInBank), (.tr909, tr909State.selectedBank, tr909State.selectedPatternInBank)] {
            if let id = PatternID(bank: bank, slot: slot) { rack.select(unit: unit, id: id) }
        }
        rack.setPCF(fxState.pcfConfiguration)
        rack.setSongArrangement(persistedSongArrangement)
        controller.publishRack(rack)
    }
    public func updateTimingParameters() { controller.setParameter(.tempo, value: Float(clock.bpm)) }
    private func setupAudioPipeline() {
        guard let adapter, let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else { return }
        // Strong immutable context captured once, no weak SwiftUI host access on audio.
        let source = AVAudioSourceNode(format: format) { [adapter] _, timestamp, frames, list in
            let hostTime = timestamp.pointee.mFlags.contains(.hostTimeValid) ? timestamp.pointee.mHostTime : 0
            adapter.render(frameCount: Int(frames), bufferList: list, hostTime: hostTime)
            return noErr
        }
        sourceNode = source
        engine.attach(source); engine.connect(source, to: engine.mainMixerNode, format: format)
        configureLowLatencyOutputBuffer()
        do { try engine.start();refreshPresentationLatency() } catch { preparationError = error.localizedDescription }
    }
    private func configureLowLatencyOutputBuffer() {
        outputBufferFrames = LowLatencyOutputBuffer.configure(audioUnit: engine.outputNode.audioUnit)
    }
    private func refreshPresentationLatency() {
        // CoreAudio may synchronously query device properties. Never do that in the 60 Hz UI poll.
        let value=sourceNode?.outputPresentationLatency ?? 0
        presentationLatency=value.isFinite ? max(0,value) : 0
    }
    func startMeterPolling() {
        guard meterTimer == nil else { return }
        meterTimer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pollTelemetry() }
        }
        RunLoop.main.add(meterTimer!, forMode: .common)
    }
    func stopMeterPolling() {
        meterTimer?.invalidate()
        meterTimer = nil
    }
    func pollTelemetry() {
        synchronizeAudioUnitParameters()
        synchronizeAutomation()
        midiRecording.synchronize()
        controller.flushPending()
        guard let t = kernel.telemetry else { return }
        lastTelemetry = t
        if outputSampleRate != t.sampleRate { outputSampleRate = t.sampleRate }
        if audioUnitHost != nil, t.samplesPerStep > 0 {
            let hostTempo = t.sampleRate * 60 / (t.samplesPerStep * 4)
            if hostTempo.isFinite, abs(clock.bpm - hostTempo) > 0.001 { clock.bpm = hostTempo }
        }
        if (audioUnitHost != nil || t.songModeEnabled), clock.isPlaying != t.isPlaying { clock.isPlaying = t.isPlaying }
        synth1State.updateSynthPlayback(engine: t.synthEngineOne, pattern: t.isPlaying ? t.unitPositions[0].pattern : nil)
        synth2State.updateSynthPlayback(engine: t.synthEngineTwo, pattern: t.isPlaying ? t.unitPositions[1].pattern : nil)
        let phase = Float(t.pcfPhase)
        if fxState.pcfPlayhead != phase { fxState.pcfPlayhead = phase }
        clock.stepIndex = t.step
        if songState.playheadBeat != t.songPositionBeat { songState.playheadBeat = t.songPositionBeat }
        let currentBar = t.songModeEnabled ? Int(t.songPositionBeat / 4) + 1 : (t.step / 16) + 1
        if clock.songBar != currentBar { clock.songBar = currentBar }
        let frame=playbackTimeline.update(t,now:mach_absolute_time(),ticksPerSecond:HostClock.ticksPerSecond,
            outputLatency:presentationLatency + kernel.outputLatency,transportPlaying:clock.isPlaying)
        for unit in 0..<4 { playbackIndicators[unit].update(position:frame.positions[unit],playing:frame.isPlaying,beatPosition:unit < 2 ? frame.synthBeatPositions[unit] : 0) }
        pollCount+=1
        if pollCount % 60 == 0 { kernel.reclaimDrumSamples() }
        guard pollCount%2 == 0 else { return }
        let l = min(1, max(t.peakL, vuMeter.levelL * 0.72)), r = min(1, max(t.peakR, vuMeter.levelR * 0.72))
        if vuMeter.levelL != l { vuMeter.levelL = l }; if vuMeter.levelR != r { vuMeter.levelR = r }
        if vuMeter.clipL != (t.peakL >= 0.99) { vuMeter.clipL = t.peakL >= 0.99 }
        if vuMeter.clipR != (t.peakR >= 0.99) { vuMeter.clipR = t.peakR >= 0.99 }
    }
    func settleOfflineControls() {
        // The isolated owner drains its bounded command queue without advancing time.
        for _ in 0..<2 {
            controller.flushPending()
            kernel.settleOfflineControls()
        }
    }

    internal var offlineSamplesPerStep: Double { kernel.telemetry?.samplesPerStep ?? 0 }
    internal func renderOffline(frameCount: Int, left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>) {
        guard frameCount > 0 else { return }
        controller.flushPending()
        guard adapter != nil else { left.update(repeating: 0, count: frameCount); right.update(repeating: 0, count: frameCount); return }
        var offset = 0
        while offset < frameCount {
            let count = min(1024, frameCount - offset)
            kernel.render(frameCount: count, left: left.advanced(by: offset), right: right.advanced(by: offset)); offset += count
        }
    }
    public func startPlayback() {
        midiRecording.finishAll()
        onLiveReset?()
        guard preparationError == nil else { return }
        publishPatterns(); if isRecording { midiRecording.begin(); controller.setRecordingArmed(true) }; controller.start(); clock.isPlaying = true
    }
    public func stopPlayback() {
        midiRecording.finishAll()
        try? automationState.session.disarmAll()
        controller.stop();onLiveReset?();clock.isPlaying=false;clock.stepIndex=0;clock.songBar=1;playbackTimeline.reset()
        for indicator in playbackIndicators { indicator.update(position:.init(step:0,pattern:0),playing:false) }
    }
    public func togglePlayback() { if clock.isPlaying { stopPlayback() } else { startPlayback() } }
    public func rewind() { try? automationState.session.disarmAll(); midiRecording.finishAll(); onLiveReset?(); controller.rewind(); clock.stepIndex = 0; clock.songBar = 1 }
    public func previewNote(unit: Int, midiNote: Int, accent: Bool = false) {
        guard preparationError == nil else { return }
        controller.preview(unit: unit == 1 ? .tb303One : .tb303Two, midiNote: midiNote, accent: accent)
    }
    /// Prepare the replacement completely before touching the running session.
    /// A decode/validation failure leaves transport, voices, and source node intact.
    public func selectBackend(_ backend: SoundEngineBackend) throws {
        guard audioUnitHost == nil else { throw RackDocumentError.invalid("Die Audio Unit verwendet den nativen Host-Renderer.") }
        guard backend != soundEngineBackend else { return }
        guard backend == .cxxDirect || fxState.pcfConfiguration.mode == .classic else { throw RackDocumentError.invalid("Custom-PCF benötigt die native Engine. Zuerst Classic wählen.") }
        guard let samples = sampleLibrary else { throw RenderPreparationError.samplesNotPrepared }
        let replacement=RenderKernel(backend:backend)
        try replacement.prepare(configuration:.init(sampleRate:sampleRate,maxFrames:1024),samples:samples)
        install(replacement:replacement,samples:samples,rate:sampleRate)
        soundEngineBackend=backend
    }
    public func replaceSamples(urls: [Int: URL], unit: Int? = nil) throws {
        let samples = try prepareSamples(urls: urls)
        try replacePreparedSamples(samples, unit: unit)
        if let unit, unit == 2 || unit == 3 { loadedModIDs[unit - 2] = nil }
        else { loadedModIDs = [nil, nil] }
    }
    func replacePreparedSamples(_ samples: PreparedSampleLibrary, unit: Int? = nil) throws {
        if let audioUnitHost { try audioUnitHost.replaceSamples(samples, unit: unit); sampleLibrary = samples; return }
        if kernel.hotSwapSamples(samples, unit: unit) {
            sampleLibrary = samples
            return
        }
        let replacement = RenderKernel(backend: soundEngineBackend)
        try replacement.prepare(configuration: .init(sampleRate: sampleRate, maxFrames: 1024), samples: samples)
        install(replacement: replacement, samples: samples, rate: sampleRate)
    }
    /// Invoked after device configuration changes. It never changes running DSP
    /// in place; the replacement is prepared before the old callback is closed.
    internal func reconfigure(sampleRate rate: Double) throws {
        guard let samples = sampleLibrary else { throw RenderPreparationError.samplesNotPrepared }
        let replacement = RenderKernel(backend:soundEngineBackend)
        try replacement.prepare(configuration: .init(sampleRate: rate, maxFrames: 1024), samples: samples)
        install(replacement: replacement, samples: samples, rate: rate)
    }
    private func install(replacement: RenderKernel, samples: PreparedSampleLibrary, rate: Double, restartDevice: Bool? = nil) {
        let hadDevice = restartDevice ?? (sourceNode != nil)
        shutdown()
        do { try automationState.session.replaceRuntime(replacement.automationRuntime) }
        catch { recordingError = error.localizedDescription }
        automationState.synchronize()
        kernel = replacement; sampleLibrary = samples; sampleRate = rate
        outputSampleRate = rate
        controller = EngineController(mailbox: replacement.mailbox)
        controller.onLiveOverflow = { [weak self] in self?.stopPlayback() }
        adapter = AudioBufferAdapter(kernel: replacement, maximumFrames: 1024)
        preparationError = nil
        cancellables.removeAll(); bindMixer(); bindSong(); bindStates(); setupFXRoutingMutualExclusion(); publishPatterns()
        // Replacement replays validated state; only a real settings edit may
        // clamp stored controls. bindStates reinstalls future-edit limits.
        if let profile = appliedSettings { publishUnitTrims(profile, replacingOwner: true) }
        if pollingEnabled { startMeterPolling() }
        if hadDevice { setupAudioPipeline() }
    }
    var currentAudioOutputID: AudioDeviceID? { AudioOutputDevices.currentID(engine.outputNode.audioUnit) }
    func selectAudioOutput(_ device: AudioOutputDevice) throws {
        guard audioUnitHost == nil, let samples = sampleLibrary else { throw RenderPreparationError.samplesNotPrepared }
        if currentAudioOutputID == device.id { return }
        // Allocate/decode before closing the running callback. Device APIs stay on MainActor.
        let replacement = RenderKernel(backend: soundEngineBackend)
        try replacement.prepare(configuration: .init(sampleRate: device.sampleRate, maxFrames: 1024), samples: samples)
        let oldDevice = currentAudioOutputID
        let hadDevice = sourceNode != nil
        shutdown()
        do {
            try AudioOutputDevices.select(device.id, unit: engine.outputNode.audioUnit)
            install(replacement: replacement, samples: samples, rate: device.sampleRate, restartDevice: hadDevice)
        } catch {
            if let oldDevice { try? AudioOutputDevices.select(oldDevice, unit: engine.outputNode.audioUnit) }
            adapter = AudioBufferAdapter(kernel: kernel, maximumFrames: 1024)
            rt_callback_open(kernel.mailbox.handle)
            if pollingEnabled { startMeterPolling() }
            if hadDevice { setupAudioPipeline() }
            throw error
        }
    }
    public func shutdown() {
        stopPlayback(); meterTimer?.invalidate(); meterTimer = nil
        adapter?.close(); engine.stop(); adapter?.waitForCallbacks()
        if let sourceNode { engine.detach(sourceNode) }; sourceNode = nil
        adapter = nil
    }
    public func loadRBSSong(_ song: RBSSong) {
        try? automationState.session.load(nil)
        automationState.synchronize()
        restoreMixer(nil)
        songState.load(SongArrangement())
        soloState.reset()
        synth1State.synthPatch = SynthPatch(); synth2State.synthPatch = SynthPatch()
        tr909State.linnDrumPatch = LinnDrumPatch()
        documentURL = nil; documentTitle = song.title
        clock.bpm = song.bpm
        
        // Load Synth 1
        synth1State.patterns = song.synth1Patterns
        synth1State.selectedBank = song.synth1SelectedPattern / 8
        synth1State.selectedPatternInBank = song.synth1SelectedPattern % 8
        synth1State.waveform = song.synth1Waveform
        synth1State.tune = song.synth1Tune
        synth1State.cutoff = song.synth1Cutoff
        synth1State.resonance = song.synth1Reso
        synth1State.envMod = song.synth1EnvMod
        synth1State.decay = song.synth1Decay
        synth1State.accent = song.synth1Accent
        
        // Load Synth 2
        synth2State.patterns = song.synth2Patterns
        synth2State.selectedBank = song.synth2SelectedPattern / 8
        synth2State.selectedPatternInBank = song.synth2SelectedPattern % 8
        synth2State.waveform = song.synth2Waveform
        synth2State.tune = song.synth2Tune
        synth2State.cutoff = song.synth2Cutoff
        synth2State.resonance = song.synth2Reso
        synth2State.envMod = song.synth2EnvMod
        synth2State.decay = song.synth2Decay
        synth2State.accent = song.synth2Accent
        
        // Load TR-808
        tr808State.patterns = song.tr808Patterns
        tr808State.selectedBank = song.tr808SelectedPattern / 8
        tr808State.selectedPatternInBank = song.tr808SelectedPattern % 8
        tr808State.accentLevel = song.tr808Accent
        tr808State.bdTone = song.tr808BdTone
        tr808State.bdDecay = song.tr808BdDecay
        tr808State.bdLevel = song.tr808BdLevel
        tr808State.sdTune = song.tr808SdTune
        tr808State.sdSnappy = song.tr808SdSnappy
        tr808State.sdLevel = song.tr808SdLevel
        tr808State.ltTune = song.tr808LtTune
        tr808State.ltLevel = song.tr808LtLevel
        tr808State.ltIsConga = song.tr808LtIsConga
        tr808State.mtTune = song.tr808MtTune
        tr808State.mtLevel = song.tr808MtLevel
        tr808State.mtIsConga = song.tr808MtIsConga
        tr808State.htTune = song.tr808HtTune
        tr808State.htLevel = song.tr808HtLevel
        tr808State.htIsConga = song.tr808HtIsConga
        tr808State.rsLevel = song.tr808RsLevel
        tr808State.rsIsClaves = song.tr808RsIsClaves
        tr808State.cpLevel = song.tr808CpLevel
        tr808State.cpIsMaracas = song.tr808CpIsMaracas
        tr808State.cbLevel = song.tr808CbLevel
        tr808State.cyTone = song.tr808CyTone
        tr808State.cyDecay = song.tr808CyDecay
        tr808State.cyLevel = song.tr808CyLevel
        tr808State.ohDecay = song.tr808OhDecay
        tr808State.ohLevel = song.tr808OhLevel
        tr808State.chLevel = song.tr808ChLevel
        
        // Load TR-909
        tr909State.patterns = song.tr909Patterns
        tr909State.selectedBank = song.tr909SelectedPattern / 8
        tr909State.selectedPatternInBank = song.tr909SelectedPattern % 8
        tr909State.flamTime = song.tr909FlamTime
        tr909State.accentLevel = song.tr909Accent
        tr909State.bdtune = song.tr909BdTune
        tr909State.bdAttack = song.tr909BdAttack
        tr909State.bdDecay = song.tr909BdDecay
        tr909State.bdLevel = song.tr909BdLevel
        tr909State.sdTune = song.tr909SdTune
        tr909State.sdTone = song.tr909SdTone
        tr909State.sdSnappy = song.tr909SdSnappy
        tr909State.sdLevel = song.tr909SdLevel
        tr909State.ltTune = song.tr909LtTune
        tr909State.ltDecay = song.tr909LtDecay
        tr909State.ltLevel = song.tr909LtLevel
        tr909State.mtTune = song.tr909MtTune
        tr909State.mtDecay = song.tr909MtDecay
        tr909State.mtLevel = song.tr909MtLevel
        tr909State.htTune = song.tr909HtTune
        tr909State.htDecay = song.tr909HtDecay
        tr909State.htLevel = song.tr909HtLevel
        tr909State.rsLevel = song.tr909RsLevel
        tr909State.cpLevel = song.tr909CpLevel
        tr909State.chDecay = song.tr909ChDecay
        tr909State.ohDecay = song.tr909OhDecay
        tr909State.hhLevel = song.tr909HhLevel
        tr909State.ccTune = song.tr909CcTune
        tr909State.ccLevel = song.tr909CcLevel
        tr909State.rcTune = song.tr909RcTune
        tr909State.rcLevel = song.tr909RcLevel
        
        // Load Master FX Parameters
        synth1State.compOn = false; synth2State.compOn = false
        tr808State.compOn = false; tr909State.compOn = false
        fxState.masterVolume = song.masterVolume
        fxState.masterCompOn = song.masterCompOn
        fxState.delayOn = song.delayOn
        fxState.delaySteps = song.delaySteps
        fxState.delayIsTriplet = song.delayIsTriplet
        fxState.delayFeedback = song.delayFeedback
        fxState.delayPan = song.delayPan
        fxState.pcfOn = song.pcfOn
        fxState.pcfPattern = song.pcfPattern
        fxState.pcfIsBP = song.pcfIsBP
        fxState.pcfFreq = song.pcfFreq
        fxState.pcfQ = song.pcfQ
        fxState.pcfAmt = song.pcfAmt
        fxState.pcfDec = song.pcfDec
        fxState.distOn = song.distOn
        fxState.distAmount = song.distAmount
        fxState.distShape = song.distShape
        fxState.compOn = song.compOn
        fxState.compRatio = song.compRatio
        fxState.compThres = song.compThres
        
        // Load Unit Mixer Strips
        synth1State.isMixOn = song.synth1MixOn
        synth1State.volume = song.synth1Volume
        synth1State.pan = song.synth1Pan
        synth1State.delaySend = song.synth1DelaySend
        synth1State.distOn = song.synth1DistOn
        synth1State.pcfOn = (song.pcfRoutedChannel == 1)
        
        synth2State.isMixOn = song.synth2MixOn
        synth2State.volume = song.synth2Volume
        synth2State.pan = song.synth2Pan
        synth2State.delaySend = song.synth2DelaySend
        synth2State.distOn = song.synth2DistOn
        synth2State.pcfOn = (song.pcfRoutedChannel == 2)
        
        tr808State.isMixOn = song.tr808MixOn
        tr808State.volume = song.tr808Volume
        tr808State.pan = song.tr808Pan
        tr808State.delaySend = song.tr808DelaySend
        tr808State.distOn = song.tr808DistOn
        tr808State.pcfOn = (song.pcfRoutedChannel == 3)
        
        tr909State.isMixOn = song.tr909MixOn
        tr909State.volume = song.tr909Volume
        tr909State.pan = song.tr909Pan
        tr909State.delaySend = song.tr909DelaySend
        tr909State.distOn = song.tr909DistOn
        tr909State.pcfOn = (song.pcfRoutedChannel == 4)
        
        publishPatterns()
    }
}
