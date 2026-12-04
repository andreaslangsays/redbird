import Foundation
import RealtimeSupport
import RedbirdNativeEngine
import RedbirdReferenceDSP

/// Sole owner of all mutable running DSP. prepare is HOST-only while callback is stopped;
/// render is single-consumer. Nothing in this type observes SwiftUI or Combine.
public final class RenderKernel {
    public let mailbox = EngineMailbox()
    public let automationRuntime = AutomationRuntime()
    // HOST binds/clears while the callback gate is closed. The renderer owns this pointer.
    var automationFeedbackControls: OpaquePointer?
    public let backend: SoundEngineBackend
    private var blockHostTime: UInt64=0, blockStartClock: UInt64=0, lastTickClock: UInt64=0
    private var hasTriggered=false, previousWasPlaying=false
    private var alternative: AlternativeRackAdapter?
    private var cxxAdapter: CxxDirectAdapter?
    // HOST ONLY: serialize scope reads/controls with adapter replacement. Audio
    // never acquires this lock. Close/drain the callback gate BEFORE prepare;
    // no thread may wait for a callback while holding this lock.
    private let scopeHostLock = NSLock()
    private var scopeEnabled = (false, false)
    private var scopeGenerationBase: UInt64 = 0
    private let patternPlayback = PatternPlayback()
    private var synth1 = TB303Synthesizer()
    private var synth2 = TB303Synthesizer()
    private var tr808: TR808Synthesizer!
    private var tr909: TR909Synthesizer!
    private var pcfFilter = PCFFilter()
    private var fxState = RenderFXState()
    private let distortionTable = OriginalDistortion()
    private var distortion1 = WarmDistortion(sampleRate: 44100), distortion2 = WarmDistortion(sampleRate: 44100)
    private var distortion808 = WarmDistortion(sampleRate: 44100), distortion909 = WarmDistortion(sampleRate: 44100)
    private var synth1State = UnitRouting(), synth2State = UnitRouting()
    private var tr808State = UnitRouting(), tr909State = UnitRouting()
    private let rack: UnsafeMutablePointer<RTRackSnapshot>
    private let delayBufferL: UnsafeMutablePointer<Float>, delayBufferR: UnsafeMutablePointer<Float>
    private let delayBufferSize = 96000
    private var delayWriteIndex = 0
    private var sampleRate: Double = 44100, bpm: Double = 140
    private var minimumBPM: Double = 20, maximumBPM: Double = 240
    private var shuffle: Float = 0
    private var sampleClock: UInt64 = 0, acceptedRevision: UInt64 = 0, acceptedRackRevision: UInt64 = 0, generation: UInt64 = 1
    private var stepSampleCounter: Double = 0, samplesPerStepBase: Double = 4725
    private var internalStepIndex = 0, lastStep = 0
    private var isNoteGated1 = false, isNoteGated2 = false, isPlaying = false
    private var noteGateSamplesRemaining1 = 0, noteGateSamplesRemaining2 = 0
    private var previewRemaining1 = 0, previewRemaining2 = 0
    private var maximumFrames = 0, prepared = false
    private var errorCount: UInt64 = 0
    // Raw MIX choices are independent of the temporary monitor mask.
    private var storedMixMask: UInt32 = 15
    private var soloMask: UInt32 = 0
    public init(backend: SoundEngineBackend = .legacy) {
        self.backend = backend
        _ = ParameterID.mixerMixIDs.count
        _ = ParameterID.compressorRouteIDs.count
        _ = ParameterID.customPCFIDs.count
        guard let createdRack = rt_rack_create() else { preconditionFailure("Could not allocate render rack") }
        rack = createdRack
        delayBufferL = .allocate(capacity: delayBufferSize); delayBufferL.initialize(repeating: 0, count: delayBufferSize)
        delayBufferR = .allocate(capacity: delayBufferSize); delayBufferR.initialize(repeating: 0, count: delayBufferSize)
    }
    deinit { rt_rack_destroy(rack); delayBufferL.deallocate(); delayBufferR.deallocate() }
    public func prepare(configuration: RenderConfiguration, samples: PreparedSampleLibrary) throws {
        try configuration.validate()
        guard mailbox.isLockFree else { throw RenderPreparationError.atomicsNotLockFree }
        guard samples.sourceURLs.count == 46 else { throw RenderPreparationError.samplesNotPrepared }
        if backend == .cxxDirect {
            let replacement = try CxxDirectAdapter(sampleRate: configuration.sampleRate, maxFrames: configuration.maxFrames, samples: samples)
            scopeHostLock.lock()
            defer { scopeHostLock.unlock() }
            if let previous = cxxAdapter {
                var last = RedbirdScopeFrame()
                _ = previous.copyScope(unit: 0, into: &last)
                let firstGeneration = last.generation
                _ = previous.copyScope(unit: 1, into: &last)
                scopeGenerationBase &+= max(firstGeneration, last.generation)
            }
            replacement.setPCFSteps(rack: rack)
            replacement.setScopeEnabled(unit: 0, enabled: scopeEnabled.0)
            replacement.setScopeEnabled(unit: 1, enabled: scopeEnabled.1)
            cxxAdapter = replacement
            for id in ParameterID.allCases { automationRuntime.change(id,replacement.parameterValue(id),source:.restore) }
            sampleRate = configuration.sampleRate; maximumFrames = configuration.maxFrames
            minimumBPM = configuration.minimumBPM; maximumBPM = configuration.maximumBPM
            bpm = max(minimumBPM, min(maximumBPM, bpm)); samplesPerStepBase = sampleRate * 60 / (bpm * 4)
            replacement.setParameter(.tempo, value: Float(bpm))
            sampleClock = 0; stopVoices(); generation = mailbox.transportGeneration; prepared = true
            return
        }
        if backend == .nativeReference {
            let replacement = try AlternativeRackAdapter(sampleRate: configuration.sampleRate,maxFrames: configuration.maxFrames,samples:samples)
            alternative = replacement
            sampleRate=configuration.sampleRate;maximumFrames=configuration.maxFrames
            minimumBPM=configuration.minimumBPM;maximumBPM=configuration.maximumBPM
            bpm=max(minimumBPM,min(maximumBPM,bpm));samplesPerStepBase=sampleRate*60/(bpm*4)
            replacement.setParameter(.tempo,value:Float(bpm))
            sampleClock=0;stopVoices();generation=mailbox.transportGeneration;prepared=true
            return
        }
        let new808 = TR808Synthesizer(sampleRate: configuration.sampleRate, samples: samples)
        let new909 = TR909Synthesizer(sampleRate: configuration.sampleRate, samples: samples)
        synth1 = TB303Synthesizer(sampleRate: Float(configuration.sampleRate))
        synth2 = TB303Synthesizer(sampleRate: Float(configuration.sampleRate))
        tr808 = new808; tr909 = new909
        distortion1 = WarmDistortion(sampleRate: configuration.sampleRate)
        distortion2 = WarmDistortion(sampleRate: configuration.sampleRate)
        distortion808 = WarmDistortion(sampleRate: configuration.sampleRate)
        distortion909 = WarmDistortion(sampleRate: configuration.sampleRate)
        pcfFilter = PCFFilter(sampleRate: Float(configuration.sampleRate))
        sampleRate = configuration.sampleRate; maximumFrames = configuration.maxFrames
        minimumBPM = configuration.minimumBPM; maximumBPM = configuration.maximumBPM
        bpm = max(minimumBPM, min(maximumBPM, bpm))
        samplesPerStepBase = sampleRate * 60 / (bpm * 4)
        delayBufferL.update(repeating: 0, count: delayBufferSize); delayBufferR.update(repeating: 0, count: delayBufferSize)
        delayWriteIndex = 0; sampleClock = 0; stopVoices(); generation = mailbox.transportGeneration
        prepared = true
    }
    /// HOST-only; visibility/preferences may call this concurrently with audio.
    /// Units are zero-based. Other backends deliberately provide no scope data.
    public func setScopeEnabled(unit: Int, enabled: Bool) {
        guard (0..<2).contains(unit) else { return }
        scopeHostLock.lock()
        defer { scopeHostLock.unlock() }
        if unit == 0 { scopeEnabled.0 = enabled } else { scopeEnabled.1 = enabled }
        cxxAdapter?.setScopeEnabled(unit: unit, enabled: enabled)
    }

    /// HOST-only: lock-free, glitch-free live drum sample-set hot swap while playing.
    /// Returns true if swapped in place (C++ engine), false if caller must rebuild.
    @discardableResult public func hotSwapSamples(_ samples: PreparedSampleLibrary, unit: Int? = nil) -> Bool {
        guard backend == .cxxDirect, samples.sourceURLs.count == 46 else { return false }
        scopeHostLock.lock()
        defer { scopeHostLock.unlock() }
        guard prepared, let adapter = cxxAdapter else { return false }
        adapter.hotSwapSamples(samples, unit: unit)
        return true
    }

    /// HOST-only: reclaims retired drum sample banks once audio voices have released them.
    public func reclaimDrumSamples() {
        guard backend == .cxxDirect else { return }
        scopeHostLock.lock()
        defer { scopeHostLock.unlock() }
        cxxAdapter?.reclaimDrumSamples()
    }

    /// Copies into a caller-owned prepared frame. The lock only protects host
    /// replacement/lifetime; native exchange allows audio to continue freely.
    public func copyScope(unit: Int, into destination: UnsafeMutablePointer<RedbirdScopeFrame>) -> Bool {
        scopeHostLock.lock()
        defer { scopeHostLock.unlock() }
        guard (0..<2).contains(unit), let adapter = cxxAdapter else {
            destination.pointee.generation = 0
            destination.pointee.bucketCount = 0
            destination.pointee.durationSeconds = 0
            return false
        }
        let copied = adapter.copyScope(unit: unit, into: destination)
        destination.pointee.generation &+= scopeGenerationBase
        return copied
    }

    public var songModeEnabled: Bool { cxxAdapter?.songModeEnabled == true }
    public var outputLatency: TimeInterval { cxxAdapter.map { Double($0.latencyFrames) / sampleRate } ?? 0 }
    public var preparedSampleRate: Double { sampleRate }
    public var telemetry: EngineTelemetry? {
        var value = RTTelemetry()
        guard rt_read_telemetry(mailbox.handle, &value) else { return nil }
        return EngineTelemetry(value)
    }
    private func stopVoices() {
        automationRuntime.finish(.stop)
        alternative?.stop(); cxxAdapter?.stop(); patternPlayback.reset();hasTriggered=false;previousWasPlaying=false
        isPlaying = false; internalStepIndex = 0; lastStep = 0; stepSampleCounter = 0
        isNoteGated1 = false; isNoteGated2 = false; previewRemaining1 = 0; previewRemaining2 = 0
        synth1.noteOff(); synth2.noteOff(); tr808?.allNotesOff(); tr909?.allNotesOff()
        distortion1.reset(); distortion2.reset(); distortion808.reset(); distortion909.reset()
    }
    private func consumeCommands() {
        let handle = mailbox.handle
        let current = rt_generation(handle)
        // Reconcile an outgoing Stop before adopting a newly armed document configuration.
        if generation != current { stopVoices(); generation = current }
        automationRuntime.begin(beat: cxxAdapter?.songPositionBeat ?? 0, playing: isPlaying && songModeEnabled)
        // A selected pattern published with an audition must be adopted before
        // consuming that note, so the very first sample uses its selected engine.
        var token: UInt64 = 0
        if let source = rt_claim_snapshot(handle, &token) {
            rt_copy_rack(rack, source); acceptedRackRevision = rt_rack_revision(rack)
            cxxAdapter?.setPCFSteps(rack: UnsafePointer(rack))
            cxxAdapter?.setSongRack(rack: UnsafePointer(rack))
            rt_release_snapshot(handle, token)
        }
        if !isPlaying { cxxAdapter?.syncStoppedSynthEngines(rack: UnsafePointer(rack)) }
        var command = RTCommand()
        // Bounded, even if the producer replenishes while this block consumes.
        for _ in 0..<1024 {
            guard rt_pop(handle, &command) else { break }
            switch command.kind {
            case 1:
                guard let id = ParameterID(rawValue: command.parameter), let v = id.automationValidated(command.value) ?? id.validated(command.value) else { errorCount &+= 1; continue }
                apply(id, v, source: ParameterChangeSource(rawValue:command.reserved) ?? .manual)
                acceptedRevision = max(acceptedRevision, command.revision)
            case 11:
                setSoloMask(UInt32(truncatingIfNeeded: command.integer))
            case 2, 3, 4, 6, 7, 8, 9, 10, 12, 13:
                consumeTransport(command, currentGeneration: rt_generation(handle))
            default: break
            }
        }
        let finalGeneration = rt_generation(handle)
        if generation != finalGeneration { stopVoices(); generation = finalGeneration }
        if !isPlaying { cxxAdapter?.syncStoppedSynthEngines(rack: UnsafePointer(rack)) }
    }
    /// Use on an isolated offline kernel before its first render block.
    public func settleOfflineControls() {
        consumeCommands()
        cxxAdapter?.settleOfflineControls()
    }

    /// AU render-thread only. Separate from the UI SPSC producer; caller splits
    /// audio at host event offsets and must never call concurrently with render.
    public func hostSynthEngine(unit: Int) -> SynthEngineKind { cxxAdapter?.activeEngine(unit: unit) ?? .tb303 }
    public func applyHostEvent(_ command: RenderCommand) {
        consumeCommands()
        if command.storage.kind == 1 {
            if let id = ParameterID(rawValue: command.storage.parameter), let value = id.automationValidated(command.storage.value) ?? id.validated(command.storage.value) { apply(id, value, source: ParameterChangeSource(rawValue:command.storage.reserved) ?? .manual) }
        } else { consumeTransport(command.storage, currentGeneration: mailbox.transportGeneration) }
    }
    func consumeTransport(_ command: RTCommand, currentGeneration: UInt64) {
        // Reconcile Stop before accepting a subsequent Play from its generation.
        if generation != currentGeneration { stopVoices(); generation = currentGeneration }
        if !isPlaying { cxxAdapter?.syncStoppedSynthEngines(rack: UnsafePointer(rack)) }
        switch command.kind {
        case 12:
            let source = ParameterChangeSource(rawValue:command.reserved) ?? .manual
            withUnsafeBytes(of:command.mixer) { bytes in
                let values=bytes.bindMemory(to:Float.self)
                if command.value > 0.5 {
                    for id in ParameterID.mixerMixIDs {
                        guard let location=id.mixerLocation else { continue }
                        let value=values[location.unit*3+location.effect.rawValue]
                        guard value.isFinite else { continue }
                        if let adapter=cxxAdapter { automationRuntime.change(id,adapter.parameterValue(id),source:.playback) }
                        automationRuntime.change(id,max(0,min(1,value)),source:source)
                    }
                }
            }
            if let adapter=cxxAdapter { automationRuntime.change(.mixerEnabled,adapter.channelMixerEnabled ? 1:0,source:.playback) }
            automationRuntime.change(.mixerEnabled,command.value > 0.5 ? 1:0,source:source)
            cxxAdapter?.configureMixer(command)
            refreshAutomationMixerValues()
        case 13:
            let beat = Double(bitPattern: command.integer)
            if beat.isFinite && beat >= 0 { automationRuntime.finish(.discontinuity); cxxAdapter?.seekSong(to: beat); automationRuntime.begin(beat: cxxAdapter?.songPositionBeat ?? 0, playing:isPlaying && songModeEnabled) }
        case 11:
            setSoloMask(UInt32(truncatingIfNeeded: command.integer))
        case 10:
            guard command.generation == currentGeneration else { return }
            cxxAdapter?.setRecordingArmed(command.value > 0)
        case 2:
            guard command.generation == currentGeneration else { return }
            isPlaying = true; internalStepIndex = 0; stepSampleCounter = samplesPerStepBase
            alternative?.start(); cxxAdapter?.start(); automationRuntime.begin(beat: cxxAdapter?.songPositionBeat ?? 0, playing:isPlaying && songModeEnabled); patternPlayback.reset();hasTriggered=false;previousWasPlaying=false
        case 3:
            guard command.generation == currentGeneration else { return }
            automationRuntime.finish(.discontinuity)
            internalStepIndex = 0; lastStep = 0; stepSampleCounter = 0
            alternative?.rewind(); cxxAdapter?.rewind(); patternPlayback.reset();hasTriggered=false;previousWasPlaying=false
            if !isPlaying { cxxAdapter?.syncStoppedSynthEngines(rack: UnsafePointer(rack)) }
        case 6, 7, 8, 9:
            guard command.generation == currentGeneration, command.unit < 4, command.integer <= 127 else { return }
            // Live performance uses the permanent production C++ backend.
            if command.kind == 8 { cxxAdapter?.livePanic() }
            else if command.kind == 9 { cxxAdapter?.livePanic(unit: Int(command.unit)) }
            else if command.kind == 6, command.value.isFinite, command.value > 0 { cxxAdapter?.liveNoteOn(unit: Int(command.unit), note: Int(command.integer), velocity: min(1, command.value)) }
            else if command.kind == 7 { cxxAdapter?.liveNoteOff(unit: Int(command.unit), note: Int(command.integer)) }
        case 4:
            guard command.generation == currentGeneration, command.integer <= 127 else { return }
            if let alternative { if command.unit<2 { alternative.preview(unit:UInt8(command.unit),note:UInt8(command.integer),accent:command.value != 0) };return }
            if let cxxAdapter { if command.unit<2 { cxxAdapter.preview(unit:UInt8(command.unit),note:UInt8(command.integer),accent:command.value != 0) };return }
            if command.unit == 0 { synth1.noteOn(midiNote: Int(command.integer), accent: command.value != 0, slide: false); previewRemaining1 = Int(sampleRate * 0.22) }
            else if command.unit == 1 { synth2.noteOn(midiNote: Int(command.integer), accent: command.value != 0, slide: false); previewRemaining2 = Int(sampleRate * 0.22) }
        default: break
        }
    }
    private func clearCompressorRouting() {
        synth1State.compOn = false; synth2State.compOn = false; tr808State.compOn = false; tr909State.compOn = false
        synth1.compEnabled = false; synth2.compEnabled = false; fxState.masterCompOn = false
    }
    private func mixParameter(unit: Int) -> ParameterID {
        switch unit {
        case 0: return .s1IsMixOn
        case 1: return .s2IsMixOn
        case 2: return .d8IsMixOn
        default: return .d9IsMixOn
        }
    }

    private func setSoloMask(_ mask: UInt32) {
        soloMask = mask & 15
        let effective = soloMask == 0 ? storedMixMask : soloMask
        for unit in 0..<4 {
            applyParameter(mixParameter(unit: unit), effective & (1 << unit) != 0 ? 1 : 0)
        }
    }

    private func apply(_ id: ParameterID, _ value: Float, source: ParameterChangeSource = .playback) {
        if source == .manual, let cxxAdapter {
            let previous: Float
            switch id { case .s1IsMixOn: previous = storedMixMask & 1 == 0 ? 0:1
            case .s2IsMixOn: previous = storedMixMask & 2 == 0 ? 0:1
            case .d8IsMixOn: previous = storedMixMask & 4 == 0 ? 0:1
            case .d9IsMixOn: previous = storedMixMask & 8 == 0 ? 0:1
            default: previous=cxxAdapter.parameterValue(id) }
            automationRuntime.change(id,previous,source:.playback)
        }
        automationRuntime.change(id,value,source:source)
        let bit: UInt32
        switch id {
        case .s1IsMixOn: bit = 1
        case .s2IsMixOn: bit = 2
        case .d8IsMixOn: bit = 4
        case .d9IsMixOn: bit = 8
        default:
            applyParameter(id,value)
            if id.mixerLocation != nil || id == .mixerEnabled || id.isExclusiveRoute || id == .s1PcfOn || id == .s2PcfOn || id == .d8PcfOn || id == .d9PcfOn || id == .s1DistOn || id == .s2DistOn || id == .d8DistOn || id == .d9DistOn { refreshAutomationMixerValues() }
            feedbackAutomationValue(id,value)
            return
        }
        if value != 0 { storedMixMask |= bit } else { storedMixMask &= ~bit }
        let effectiveValue = soloMask == 0 ? value : (soloMask & bit != 0 ? Float(1) : 0)
        applyParameter(id, effectiveValue)
        feedbackAutomationValue(id,value)
    }

    private func feedbackAutomationValue(_ id: ParameterID, _ value: Float) {
        guard id.automationOwner != nil, let controls=automationFeedbackControls else { return }
        let index: Int32
        if let location=id.mixerLocation { index=Int32(location.unit*3+location.effect.rawValue) }
        else { index = id == .mixerEnabled ? 12 : -1 }
        _ = rt_au_feedback(controls,id.rawValue,value,index)
    }

    private func refreshAutomationMixerValues() {
        guard let adapter=cxxAdapter else { return }
        let enabled: Float=adapter.channelMixerEnabled ? 1:0
        automationRuntime.change(.mixerEnabled,enabled,source:.playback)
        feedbackAutomationValue(.mixerEnabled,enabled)
        for id in ParameterID.mixerMixIDs {
            let value=adapter.parameterValue(id)
            automationRuntime.change(id,value,source:.playback);feedbackAutomationValue(id,value)
        }
        for id in ParameterID.compressorRouteIDs {
            let value=adapter.parameterValue(id)
            automationRuntime.change(id,value,source:.playback);feedbackAutomationValue(id,value)
        }
    }

    private func applyParameter(_ id: ParameterID, _ v: Float) {
        if let alternative {
            if id == .tempo { bpm=max(minimumBPM,min(maximumBPM,Double(v)));samplesPerStepBase=sampleRate*60/(bpm*4) }
            if id == .shuffle { shuffle=v }
            alternative.setParameter(id,value:id == .tempo ? Float(bpm) : v)
            return
        }
        if let cxxAdapter {
            if id == .tempo { bpm=max(minimumBPM,min(maximumBPM,Double(v)));samplesPerStepBase=sampleRate*60/(bpm*4) }
            if id == .shuffle { shuffle=v }
            cxxAdapter.setParameter(id, value: id == .tempo ? Float(bpm) : v)
            return
        }
        switch id {
        case .lfoRateJunoDCO, .lfoRateWavetable: break
        case .d9Engine,
             .d9LinnPanBD, .d9LinnPanSD, .d9LinnPanLT, .d9LinnPanMT, .d9LinnPanHT,
             .d9LinnPanRS, .d9LinnPanCP, .d9LinnPanHH, .d9LinnPanCR, .d9LinnPanRD,
             .d9LinnTuneRS, .d9LinnTuneCP, .d9LinnTuneHH,
             .d9LinnChipBD, .d9LinnChipSD, .d9LinnChipLT, .d9LinnChipMT, .d9LinnChipHT,
             .d9LinnChipRS, .d9LinnChipCP, .d9LinnChipHH, .d9LinnChipCR, .d9LinnChipRD: break
        case .waveSkew303, .waveSkewMini3, .waveSkewJunoDCO, .waveSkewSupersaw, .waveSkewFM2, .waveSkewWavetable: break
        case .analogDrift303, .analogDriftMini3, .analogDriftJunoDCO, .analogDriftSupersaw, .analogDriftFM2, .analogDriftWavetable: break
        case .filterOrder303, .filterOrderMini3, .filterOrderJunoDCO, .filterOrderSupersaw, .filterOrderFM2, .filterOrderWavetable: break
        case .pcfMode, .customPcfFrequency, .customPcfResonance, .customPcfAmount, .customPcfSmoothing, .customPcfMaxOpening, .customPcfMaxResonance, .customPcfBandpass, .peakProtection, .slopeEngine303, .slopeEngineMini3, .slopeEngineJunoDCO, .slopeEngineSupersaw, .slopeEngineFM2, .slopeEngineWavetable,
             .resonanceEngine303, .resonanceEngineMini3, .resonanceEngineJunoDCO, .resonanceEngineSupersaw, .resonanceEngineFM2, .resonanceEngineWavetable: break // Native production controls.
        case .s1Tune: synth1.tune = v
        case .s1Cutoff: synth1.cutoff = v
        case .s1Resonance: synth1.resonance = v
        case .s1EnvMod: synth1.envMod = v
        case .s1Decay: synth1.decay = v
        case .s1Accent: synth1.accent = v
        case .s1Waveform: synth1.setWaveform((v != 0 ? .square : .sawtooth))
        case .s1Volume: synth1.volume = v
        case .s1Pan: synth1.pan = (v - 0.5) * 2
        case .s1DelaySend: synth1.delaySend = v
        case .s1IsMixOn: synth1State.isMixOn = v != 0
        case .s1DistOn: if synth1State.distOn != (v != 0) { distortion1.reset() }; synth1State.distOn = v != 0; synth1.distEnabled = v != 0
        case .s1PcfOn: synth1State.pcfOn = v != 0; synth1.pcfEnabled = v != 0
        case .s1CompOn: if v != 0 && cxxAdapter?.channelMixerEnabled != true { clearCompressorRouting() }; synth1State.compOn = v != 0; synth1.compEnabled = v != 0
        case .s2Tune: synth2.tune = v
        case .s2Cutoff: synth2.cutoff = v
        case .s2Resonance: synth2.resonance = v
        case .s2EnvMod: synth2.envMod = v
        case .s2Decay: synth2.decay = v
        case .s2Accent: synth2.accent = v
        case .s2Waveform: synth2.setWaveform((v != 0 ? .square : .sawtooth))
        case .s2Volume: synth2.volume = v
        case .s2Pan: synth2.pan = (v - 0.5) * 2
        case .s2DelaySend: synth2.delaySend = v
        case .s2IsMixOn: synth2State.isMixOn = v != 0
        case .s2DistOn: if synth2State.distOn != (v != 0) { distortion2.reset() }; synth2State.distOn = v != 0; synth2.distEnabled = v != 0
        case .s2PcfOn: synth2State.pcfOn = v != 0; synth2.pcfEnabled = v != 0
        case .s2CompOn: if v != 0 && cxxAdapter?.channelMixerEnabled != true { clearCompressorRouting() }; synth2State.compOn = v != 0; synth2.compEnabled = v != 0
        case .d8LtIsConga: tr808.ltIsConga = v != 0
        case .d8MtIsConga: tr808.mtIsConga = v != 0
        case .d8HtIsConga: tr808.htIsConga = v != 0
        case .d8RsIsClaves: tr808.rsIsClaves = v != 0
        case .d8CpIsMaracas: tr808.cpIsMaracas = v != 0
        case .d8AccentLevel: tr808.accentLevel = v
        case .d8BdTone: tr808.bdTone = v
        case .d8BdDecay: tr808.bdDecay = v
        case .d8BdLevel: tr808.bdLevel = v
        case .d8SdTune: tr808.sdTune = v
        case .d8SdSnappy: tr808.sdSnappy = v
        case .d8SdLevel: tr808.sdLevel = v
        case .d8LtTune: tr808.ltTune = v
        case .d8LtLevel: tr808.ltLevel = v
        case .d8MtTune: tr808.mtTune = v
        case .d8MtLevel: tr808.mtLevel = v
        case .d8HtTune: tr808.htTune = v
        case .d8HtLevel: tr808.htLevel = v
        case .d8RsLevel: tr808.rsLevel = v
        case .d8CpLevel: tr808.cpLevel = v
        case .d8CbLevel: tr808.cbLevel = v
        case .d8CyTone: tr808.cyTone = v
        case .d8CyDecay: tr808.cyDecay = v
        case .d8CyLevel: tr808.cyLevel = v
        case .d8OhDecay: tr808.ohDecay = v
        case .d8OhLevel: tr808.ohLevel = v
        case .d8ChLevel: tr808.chLevel = v
        case .d8Volume: tr808.volume = v
        case .d8Pan: tr808.pan = (v - 0.5) * 2
        case .d8DelaySend: tr808.delaySend = v
        case .d8IsMixOn: tr808.isMuted = !(v != 0)
        case .d8DistOn: if tr808State.distOn != (v != 0) { distortion808.reset() }; tr808State.distOn = v != 0
        case .d8PcfOn: tr808State.pcfOn = v != 0
        case .d8CompOn: if v != 0 && cxxAdapter?.channelMixerEnabled != true { clearCompressorRouting() }; tr808State.compOn = v != 0
        case .d9AccentLevel: tr909.accentLevel = v
        case .d9FlamTime: tr909.flamTime = v
        case .d9Bdtune: tr909.bdTune = v
        case .d9BdAttack: tr909.bdAttack = v
        case .d9BdDecay: tr909.bdDecay = v
        case .d9BdLevel: tr909.bdLevel = v
        case .d9SdTune: tr909.sdTune = v
        case .d9SdTone: tr909.sdTone = v
        case .d9SdSnappy: tr909.sdSnappy = v
        case .d9SdLevel: tr909.sdLevel = v
        case .d9LtTune: tr909.ltTune = v
        case .d9LtDecay: tr909.ltDecay = v
        case .d9LtLevel: tr909.ltLevel = v
        case .d9MtTune: tr909.mtTune = v
        case .d9MtDecay: tr909.mtDecay = v
        case .d9MtLevel: tr909.mtLevel = v
        case .d9HtTune: tr909.htTune = v
        case .d9HtDecay: tr909.htDecay = v
        case .d9HtLevel: tr909.htLevel = v
        case .d9RsLevel: tr909.rsLevel = v
        case .d9CpLevel: tr909.cpLevel = v
        case .d9ChDecay: tr909.chDecay = v
        case .d9OhDecay: tr909.ohDecay = v
        case .d9HhLevel: tr909.hhLevel = v
        case .d9CcTune: tr909.ccTune = v
        case .d9CcLevel: tr909.ccLevel = v
        case .d9RcTune: tr909.rcTune = v
        case .d9RcLevel: tr909.rcLevel = v
        case .d9Volume: tr909.volume = v
        case .d9Pan: tr909.pan = (v - 0.5) * 2
        case .d9DelaySend: tr909.delaySend = v
        case .d9IsMixOn: tr909.isMuted = !(v != 0)
        case .d9DistOn: if tr909State.distOn != (v != 0) { distortion909.reset() }; tr909State.distOn = v != 0
        case .d9PcfOn: tr909State.pcfOn = v != 0
        case .d9CompOn: if v != 0 && cxxAdapter?.channelMixerEnabled != true { clearCompressorRouting() }; tr909State.compOn = v != 0
        case .fxMasterVolume: fxState.masterVolume = v
        case .fxMasterCompOn: if v != 0 && cxxAdapter?.channelMixerEnabled != true { clearCompressorRouting() }; fxState.masterCompOn = v != 0
        case .fxPcfOn: fxState.pcfOn = v != 0
        case .fxPcfPattern: fxState.pcfPattern = Int(v)
        case .fxPcfIsBP: fxState.pcfIsBP = v != 0
        case .fxPcfFreq: fxState.pcfFreq = v
        case .fxPcfQ: fxState.pcfQ = v
        case .fxPcfAmt: fxState.pcfAmt = v
        case .fxPcfDec: fxState.pcfDec = v
        case .fxDelayOn: fxState.delayOn = v != 0
        case .fxDelaySteps: fxState.delaySteps = Int(v)
        case .fxDelayIsTriplet: fxState.delayIsTriplet = v != 0
        case .fxDelayFeedback: fxState.delayFeedback = v
        case .fxDelayPan: fxState.delayPan = v
        case .fxDistOn:
            if fxState.distOn != (v != 0) { distortion1.reset(); distortion2.reset(); distortion808.reset(); distortion909.reset() }
            fxState.distOn = v != 0
        case .fxDistAmount: fxState.distAmount = v
        case .fxDistShape: fxState.distShape = v
        case .fxCompOn: fxState.compOn = v != 0
        case .fxCompRatio: fxState.compRatio = v
        case .fxCompThres: fxState.compThres = v
        case .tempo: bpm = max(minimumBPM, min(maximumBPM, Double(v))); samplesPerStepBase = sampleRate * 60 / (bpm * 4)
        case .shuffle: shuffle = v
        case .trim303One, .trim303Two, .trim808, .trim909,
             .trimEngine303, .trimEngineMini3, .trimEngineJunoDCO, .trimEngineSupersaw, .trimEngineFM2, .trimEngineWavetable,
             .s1Engine, .s1Attack, .s1Release, .s1Sustain, .s1Shape, .s1Spread, .s1Motion,
             .s2Engine, .s2Attack, .s2Release, .s2Sustain, .s2Shape, .s2Spread, .s2Motion,
             .mixerEnabled,.s1DistMix,.s1PcfMix,.s1CompMix,.s2DistMix,.s2PcfMix,.s2CompMix,.d8DistMix,.d8PcfMix,.d8CompMix,.d9DistMix,.d9PcfMix,.d9CompMix: break
        }
        alternative?.setParameter(id,value:id == .tempo ? Float(bpm) : v)
        cxxAdapter?.setParameter(id, value: id == .tempo ? Float(bpm) : v)
    }
    public func renderMultiBus(frameCount: Int, leftBusses: [UnsafeMutablePointer<Float>], rightBusses: [UnsafeMutablePointer<Float>], baseOffset: Int = 0, activeSubBusMask: UInt32, hostTime: UInt64 = 0) {
        guard frameCount > 0 else { return }
        guard prepared, frameCount <= maximumFrames else {
            for b in 0..<leftBusses.count {
                leftBusses[b].advanced(by: baseOffset).update(repeating: 0, count: frameCount)
                rightBusses[b].advanced(by: baseOffset).update(repeating: 0, count: frameCount)
            }
            return
        }
        blockStartClock = sampleClock; blockHostTime = hostTime
        consumeCommands()
        if let cxxAdapter {
            let peak = renderAutomated(frameCount:frameCount,adapter:cxxAdapter) { offset,count in cxxAdapter.renderMultiBus(frameCount: count, leftBusses: leftBusses, rightBusses: rightBusses, baseOffset: baseOffset+offset, activeSubBusMask: activeSubBusMask, rack: UnsafePointer(rack), playing: isPlaying, bpm: bpm, shuffle: shuffle) }
            if cxxAdapter.songReachedEnd { isPlaying = false }
            hasTriggered = cxxAdapter.hasTriggered; previousWasPlaying = cxxAdapter.previousWasPlaying
            lastStep = cxxAdapter.lastStep; sampleClock &+= UInt64(frameCount)
            publishTelemetry(peakL: peak.0, peakR: peak.1)
            return
        }
        if !leftBusses.isEmpty && !rightBusses.isEmpty {
            render(frameCount: frameCount, left: leftBusses[0].advanced(by: baseOffset), right: rightBusses[0].advanced(by: baseOffset), hostTime: hostTime)
            for b in 1..<leftBusses.count {
                leftBusses[b].advanced(by: baseOffset).update(repeating: 0, count: frameCount)
                rightBusses[b].advanced(by: baseOffset).update(repeating: 0, count: frameCount)
            }
        }
    }
    public func render(frameCount: Int, left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, hostTime: UInt64 = 0) {
        guard frameCount > 0 else { return }
        guard prepared, frameCount <= maximumFrames else {
            left.update(repeating: 0, count: frameCount); right.update(repeating: 0, count: frameCount); return
        }
        blockStartClock=sampleClock;blockHostTime=hostTime
        consumeCommands()
        if let alternative {
            let peak=alternative.render(frameCount:frameCount,left:left,right:right,rack:UnsafePointer(rack),playing:isPlaying,bpm:bpm,shuffle:shuffle)
            if let offset=alternative.lastTickOffset { lastTickClock=sampleClock+UInt64(offset) }
            hasTriggered=alternative.hasTriggered;previousWasPlaying=alternative.previousWasPlaying
            lastStep=alternative.lastStep;sampleClock &+= UInt64(frameCount)
            publishTelemetry(peakL:peak.0,peakR:peak.1)
            return
        }
        if let cxxAdapter {
            let peak=renderAutomated(frameCount:frameCount,adapter:cxxAdapter) { offset,count in cxxAdapter.render(frameCount:count,left:left.advanced(by:offset),right:right.advanced(by:offset),rack:UnsafePointer(rack),playing:isPlaying,bpm:bpm,shuffle:shuffle) }
            hasTriggered=cxxAdapter.hasTriggered;previousWasPlaying=cxxAdapter.previousWasPlaying
            lastStep=cxxAdapter.lastStep;sampleClock &+= UInt64(frameCount)
            publishTelemetry(peakL:peak.0,peakR:peak.1)
            return
        }
        let masterGain = fxState.masterVolume
        
        var localPeakL: Float = 0.0
        var localPeakR: Float = 0.0
        let baseSamples = max(100.0, samplesPerStepBase)
        
        for frame in 0..<frameCount {
            if previewRemaining1 > 0 { previewRemaining1 -= 1; if previewRemaining1 == 0 && (!isPlaying || !isNoteGated1) { synth1.noteOff() } }
            if previewRemaining2 > 0 { previewRemaining2 -= 1; if previewRemaining2 == 0 && (!isPlaying || !isNoteGated2) { synth2.noteOff() } }
            if isPlaying {
                let isOddStep = (internalStepIndex % 2) != 0
                let shuffleOffset = isOddStep ? (Double(shuffle) * 0.33 * baseSamples) : 0.0
                let effectiveSamplesPerStep = max(100.0, baseSamples + (isOddStep ? shuffleOffset : -shuffleOffset))
                
                stepSampleCounter += 1.0
                
                // Synth 1 Gate countdown
                if isNoteGated1 {
                    noteGateSamplesRemaining1 -= 1
                    if noteGateSamplesRemaining1 <= 0 {
                        isNoteGated1 = false
                        synth1.noteOff()
                    }
                }
                
                // Synth 2 Gate countdown
                if isNoteGated2 {
                    noteGateSamplesRemaining2 -= 1
                    if noteGateSamplesRemaining2 <= 0 {
                        isNoteGated2 = false
                        synth2.noteOff()
                    }
                }
                
                // Trigger 16th step tick synchronously across ALL 4 units
                if stepSampleCounter >= effectiveSamplesPerStep {
                    lastTickClock=sampleClock+UInt64(frame);previousWasPlaying=hasTriggered;hasTriggered=true
                    stepSampleCounter -= effectiveSamplesPerStep
                    
                    // --- Advance Synth 1 ---
                    let cursor1 = patternPlayback.beginStep(rack: UnsafePointer(rack), unit: 0)
                    let step1 = rt_step(cursor1.pattern, UInt32(cursor1.step))
                    if rt_synth_has_free_notes(rt_synth_pattern(UnsafePointer(rack), 0, cursor1.id)) != 0 {
                        synth1.noteOff(); isNoteGated1 = false
                    } else if !(step1.flags & 4 != 0) {
                        synth1.noteOn(midiNote: Int(step1.note), accent: (step1.flags & 1 != 0), slide: (step1.flags & 2 != 0))
                        isNoteGated1 = true
                        noteGateSamplesRemaining1 = (step1.flags & 2 != 0) ? Int(effectiveSamplesPerStep) : Int(effectiveSamplesPerStep * (step1.reserved == 0 ? 0.6 : Double(step1.reserved)/127))
                    } else {
                        if (step1.flags & 2 != 0) {
                            synth1.pauseWithSlide(midiNote: Int(step1.note))
                        } else {
                            synth1.noteOff()
                        }
                        isNoteGated1 = false
                    }
                    
                    // --- Advance Synth 2 ---
                    let cursor2 = patternPlayback.beginStep(rack: UnsafePointer(rack), unit: 1)
                    let step2 = rt_step(cursor2.pattern, UInt32(cursor2.step))
                    if rt_synth_has_free_notes(rt_synth_pattern(UnsafePointer(rack), 1, cursor2.id)) != 0 {
                        synth2.noteOff(); isNoteGated2 = false
                    } else if !(step2.flags & 4 != 0) {
                        synth2.noteOn(midiNote: Int(step2.note), accent: (step2.flags & 1 != 0), slide: (step2.flags & 2 != 0))
                        isNoteGated2 = true
                        noteGateSamplesRemaining2 = (step2.flags & 2 != 0) ? Int(effectiveSamplesPerStep) : Int(effectiveSamplesPerStep * (step2.reserved == 0 ? 0.6 : Double(step2.reserved)/127))
                    } else {
                        if (step2.flags & 2 != 0) {
                            synth2.pauseWithSlide(midiNote: Int(step2.note))
                        } else {
                            synth2.noteOff()
                        }
                        isNoteGated2 = false
                    }
                    
                    // --- Advance TR-808 (Zero-allocation pattern query) ---
                    let cursor808 = patternPlayback.beginStep(rack: UnsafePointer(rack), unit: 2)
                    tr808.triggerFixedPatternStep(pattern: cursor808.pattern, step: cursor808.step)
                    
                    // --- Advance TR-909 (Zero-allocation pattern query) ---
                    let cursor909 = patternPlayback.beginStep(rack: UnsafePointer(rack), unit: 3)
                    tr909.triggerFixedPatternStep(pattern: cursor909.pattern, step: cursor909.step)
                    
                    // Trigger PCF rhythmic pattern
                    if fxState.pcfOn {
                        pcfFilter.triggerStep(stepIndex: internalStepIndex, pattern: fxState.pcfPattern, amount: fxState.pcfAmt, decay: fxState.pcfDec)
                    }
                    
                    // Lock-free store of current step index for UI
                    lastStep = internalStepIndex
                    
                    internalStepIndex = (internalStepIndex + 1) % 16
                }
            }
            
            // Compressor helper (Redbird Manual p. 66)
            func applyComp(_ inL: Float, _ inR: Float) -> (Float, Float) {
                guard fxState.compOn else { return (inL, inR) }
                let peak = max(abs(inL), abs(inR))
                if peak.isNaN || peak.isInfinite { return (0.0, 0.0) }
                guard peak > 0.001 else { return (inL, inR) }
                
                let thres = 0.15 + (1.0 - fxState.compThres) * 0.70
                if peak > thres {
                    let over = peak - thres
                    let ratio = 1.0 + fxState.compRatio * 7.0
                    var gainReduction = 1.0 - (over * (1.0 - 1.0 / ratio)) / peak
                    if gainReduction.isNaN || gainReduction.isInfinite { gainReduction = 1.0 }
                    gainReduction = max(0.05, min(1.0, gainReduction))
                    var outL = inL * gainReduction
                    var outR = inR * gainReduction
                    if outL.isNaN || outL.isInfinite { outL = 0.0 }
                    if outR.isNaN || outR.isInfinite { outR = 0.0 }
                    return (outL, outR)
                }
                return (inL, inR)
            }
            
            // Device generators already apply their fader/pan. Distortion is per-device;
            // all audible PCF sources share one stereo insert and one envelope advance.
            var (s1L, s1R) = synth1.processSample()
            (s1L, s1R) = distortion1.process(left: s1L, right: s1R, enabled: synth1.distEnabled && fxState.distOn,
                amount: fxState.distAmount, shape: fxState.distShape, table: distortionTable)
            if !synth1State.isMixOn { s1L = 0; s1R = 0 }
            var (s2L, s2R) = synth2.processSample()
            (s2L, s2R) = distortion2.process(left: s2L, right: s2R, enabled: synth2.distEnabled && fxState.distOn,
                amount: fxState.distAmount, shape: fxState.distShape, table: distortionTable)
            if !synth2State.isMixOn { s2L = 0; s2R = 0 }
            var (d8L, d8R) = tr808.processSample()
            (d8L, d8R) = distortion808.process(left: d8L, right: d8R, enabled: tr808State.distOn && fxState.distOn,
                amount: fxState.distAmount, shape: fxState.distShape, table: distortionTable)
            var (d9L, d9R) = tr909.processSample()
            (d9L, d9R) = distortion909.process(left: d9L, right: d9R, enabled: tr909State.distOn && fxState.distOn,
                amount: fxState.distAmount, shape: fxState.distShape, table: distortionTable)
            let route1 = fxState.pcfOn && synth1State.pcfOn && synth1State.isMixOn && synth1.volume > 0
            let route2 = fxState.pcfOn && synth2State.pcfOn && synth2State.isMixOn && synth2.volume > 0
            let route8 = fxState.pcfOn && tr808State.pcfOn && !tr808.isMuted && tr808.volume > 0
            let route9 = fxState.pcfOn && tr909State.pcfOn && !tr909.isMuted && tr909.volume > 0
            let routeCount = (route1 ? 1 : 0) + (route2 ? 1 : 0) + (route8 ? 1 : 0) + (route9 ? 1 : 0)
            // Preserve PCF -> compressor -> send for one source. With multiple
            // sources the source compressor/send precedes the common PCF insert.
            if routeCount == 0 {
                // Silent routing still advances the shared envelope once per
                // sample; discard its output so a muted bus stays silent.
                _ = pcfFilter.process(left: 0, right: 0, isBP: fxState.pcfIsBP, baseFreq: fxState.pcfFreq, q: fxState.pcfQ, amount: fxState.pcfAmt)
            }
            if routeCount == 1 {
                if route1 { (s1L, s1R) = pcfFilter.process(left: s1L, right: s1R, isBP: fxState.pcfIsBP, baseFreq: fxState.pcfFreq, q: fxState.pcfQ, amount: fxState.pcfAmt) }
                if route2 { (s2L, s2R) = pcfFilter.process(left: s2L, right: s2R, isBP: fxState.pcfIsBP, baseFreq: fxState.pcfFreq, q: fxState.pcfQ, amount: fxState.pcfAmt) }
                if route8 { (d8L, d8R) = pcfFilter.process(left: d8L, right: d8R, isBP: fxState.pcfIsBP, baseFreq: fxState.pcfFreq, q: fxState.pcfQ, amount: fxState.pcfAmt) }
                if route9 { (d9L, d9R) = pcfFilter.process(left: d9L, right: d9R, isBP: fxState.pcfIsBP, baseFreq: fxState.pcfFreq, q: fxState.pcfQ, amount: fxState.pcfAmt) }
            }
            if synth1State.compOn { (s1L, s1R) = applyComp(s1L, s1R) }
            if synth2State.compOn { (s2L, s2R) = applyComp(s2L, s2R) }
            if tr808State.compOn { (d8L, d8R) = applyComp(d8L, d8R) }
            if tr909State.compOn { (d9L, d9R) = applyComp(d9L, d9R) }
            let sendL = s1L * synth1.delaySend + s2L * synth2.delaySend + d8L * tr808.delaySend + d9L * tr909.delaySend
            let sendR = s1R * synth1.delaySend + s2R * synth2.delaySend + d8R * tr808.delaySend + d9R * tr909.delaySend
            var busL: Float = 0, busR: Float = 0
            if routeCount > 1 {
                if route1 { busL += s1L; busR += s1R; s1L = 0; s1R = 0 }
                if route2 { busL += s2L; busR += s2R; s2L = 0; s2R = 0 }
                if route8 { busL += d8L; busR += d8R; d8L = 0; d8R = 0 }
                if route9 { busL += d9L; busR += d9R; d9L = 0; d9R = 0 }
                (busL, busR) = pcfFilter.process(left: busL, right: busR, isBP: fxState.pcfIsBP, baseFreq: fxState.pcfFreq, q: fxState.pcfQ, amount: fxState.pcfAmt)
            }

            // Stereo Delay send & return
            var delayOutL: Float = 0.0
            var delayOutR: Float = 0.0
            if fxState.delayOn {
                let dlyInL = sendL
                let dlyInR = sendR
                
                let stepMultiplier = fxState.delayIsTriplet ? (2.0 / 3.0) : 1.0
                let delaySamplesDouble = max(100.0, min(Double(delayBufferSize - 100), baseSamples * stepMultiplier * Double(fxState.delaySteps)))
                let delayOffset = Int(delaySamplesDouble)
                let readIdx = (delayWriteIndex - delayOffset + delayBufferSize) % delayBufferSize
                
                let delayedL = delayBufferL[readIdx]
                let delayedR = delayBufferR[readIdx]
                
                let fb = min(0.92, fxState.delayFeedback)
                delayBufferL[delayWriteIndex] = dlyInL + delayedL * fb
                delayBufferR[delayWriteIndex] = dlyInR + delayedR * fb
                
                let pan = fxState.delayPan
                delayOutL = delayedL * (1.0 - pan * 0.5) + delayedR * ((1.0 - pan) * 0.5)
                delayOutR = delayedR * (pan * 0.5) + delayedL * (pan * 0.5)
                
                delayWriteIndex = (delayWriteIndex + 1) % delayBufferSize
            }
            
            // Master sum
            var finalL = (s1L + s2L + d8L + d9L + busL + delayOutL) * masterGain
            var finalR = (s1R + s2R + d8R + d9R + busR + delayOutR) * masterGain
            
            // Master Compressor (if routed to Master, Manual p. 66)
            if fxState.masterCompOn {
                (finalL, finalR) = applyComp(finalL, finalR)
            }
            
            if finalL.isNaN || finalL.isInfinite { finalL = 0.0 }
            if finalR.isNaN || finalR.isInfinite { finalR = 0.0 }
            finalL = max(-1.0, min(1.0, finalL))
            finalR = max(-1.0, min(1.0, finalR))
            
            left[frame] = finalL
            right[frame] = finalR

            localPeakL = max(localPeakL, abs(finalL))
            localPeakR = max(localPeakR, abs(finalR))
            
            sampleClock &+= 1
        }
        
        publishTelemetry(peakL:localPeakL,peakR:localPeakR)
    }
    /// Shared mono/multibus scheduler. Each due lane is binary-seeked and coalesced
    /// before the sample that hears it; native DSP receives contiguous spans.
    private func renderAutomated(frameCount: Int, adapter: CxxDirectAdapter, span: (Int,Int)->(Float,Float)) -> (Float,Float) {
        var offset=0;var peakL:Float=0;var peakR:Float=0
        while offset<frameCount {
            let beat=adapter.songPositionBeat
            automationRuntime.begin(beat:beat,playing:isPlaying && adapter.songModeEnabled)
            adapter.automationStopsAtSongEnd = automationRuntime.armedMask != 0
            automationRuntime.applyDue(beat:beat) { id,value in self.apply(id,value,source:.playback) }
            var count=frameCount-offset
            if isPlaying && adapter.songModeEnabled {
                let delta=bpm/(60*sampleRate)
                count=automationRuntime.framesToNext(beat:beat,beatsPerSample:delta,maximum:count)
                count=min(count,max(1,Int(ceil((rt_song_duration(rack)-beat)/delta-0.000001))))
            }
            let peak=span(offset,count);peakL=max(peakL,peak.0);peakR=max(peakR,peak.1)
            if let tick=adapter.lastTickOffset { lastTickClock=sampleClock+UInt64(offset+tick) }
            offset+=count
            if adapter.songReachedEnd && isPlaying { automationRuntime.begin(beat:adapter.songPositionBeat,playing:true);automationRuntime.finish(.songEnd);isPlaying=false }
            automationRuntime.complete(beat:adapter.songPositionBeat,playing:isPlaying && adapter.songModeEnabled)
        }
        return (peakL,peakR)
    }
    private func publishTelemetry(peakL:Float,peakR:Float) {
        var t = RTTelemetry()
        t.pcfPhase = cxxAdapter?.pcfPhase ?? 0
        t.songPositionBeat = cxxAdapter?.songPositionBeat ?? 0
        t.songModeEnabled = songModeEnabled ? 1 : 0
        t.synthBeatOne = cxxAdapter?.activeSynthBeat(unit: 0) ?? alternative?.activeSynthBeat(unit: 0) ?? (isPlaying ? Double(patternPlayback.position(unit: 0).step) * 0.25 : 0)
        t.synthBeatTwo = cxxAdapter?.activeSynthBeat(unit: 1) ?? alternative?.activeSynthBeat(unit: 1) ?? (isPlaying ? Double(patternPlayback.position(unit: 1).step) * 0.25 : 0)
        t.synthLoopDurationOne = cxxAdapter?.activeSynthLoopDuration(unit: 0) ?? 0
        t.synthLoopDurationTwo = cxxAdapter?.activeSynthLoopDuration(unit: 1) ?? 0
        t.synthLoopStartOne = cxxAdapter?.activeSynthLoopStart(unit: 0) ?? 0
        t.synthLoopStartTwo = cxxAdapter?.activeSynthLoopStart(unit: 1) ?? 0
        t.synthEngineOne = UInt64((cxxAdapter?.activeEngine(unit: 0) ?? .tb303).rawValue)
        t.synthEngineTwo = UInt64((cxxAdapter?.activeEngine(unit: 1) ?? .tb303).rawValue)
        t.pcfMask = (synth1State.pcfOn ? 1 : 0) | (synth2State.pcfOn ? 2 : 0) | (tr808State.pcfOn ? 4 : 0) | (tr909State.pcfOn ? 8 : 0)
        t.compMask = (synth1State.compOn ? 1 : 0) | (synth2State.compOn ? 2 : 0) | (tr808State.compOn ? 4 : 0) | (tr909State.compOn ? 8 : 0) | (fxState.masterCompOn ? 16 : 0)
        t.lastTickClock=lastTickClock;t.blockStartClock=blockStartClock;t.blockHostTime=blockHostTime;t.sampleRate=sampleRate
        t.hasTriggered=hasTriggered ? 1 : 0;t.previousWasPlaying=previousWasPlaying ? 1 : 0
        let positions = cxxAdapter?.patternPlayback ?? alternative?.patternPlayback ?? patternPlayback
        for unit:UInt32 in 0..<4 {
            let current=positions.position(unit:unit),previous=positions.position(unit:unit,previous:true)
            rt_set_unit_telemetry(&t,unit,UInt64(current.step),UInt64(current.pattern),UInt64(previous.step),UInt64(previous.pattern))
        }
        if let cxxAdapter { t.pcfMask = cxxAdapter.pcfMask; t.compMask = cxxAdapter.compMask }
        else if let alternative { t.pcfMask=alternative.pcfMask; t.compMask=alternative.compMask }
        t.rackRevision = acceptedRackRevision; t.samplesPerStep = samplesPerStepBase
        t.revision = acceptedRevision; t.generation = generation; t.sampleClock = sampleClock
        t.recordingSeconds = cxxAdapter?.recordingSeconds ?? 0
        t.recordingLimitReached = cxxAdapter?.recordingLimitReached == true ? 1 : 0
        t.step = UInt64(lastStep); t.playing = isPlaying && t.recordingLimitReached == 0 ? 1 : 0
        t.queueDepth = rt_queue_depth(mailbox.handle); t.errors = errorCount
        t.peakL = peakL; t.peakR = peakR
        rt_write_telemetry(mailbox.handle, &t)
    }
}
