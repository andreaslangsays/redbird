import Foundation
import RedbirdCore

struct RackParameterBinding {
    let id: ParameterID
    let read: () -> Float
    let write: (Float) -> Void
}

extension AudioEngine {
    func parameterBindings() -> [RackParameterBinding] {
        [
            .init(id: .s1Tune, read: { [synth1State] in synth1State.tune }, write: { [synth1State] value in synth1State.tune = value }),
            .init(id: .s1Cutoff, read: { [synth1State] in synth1State.cutoff }, write: { [synth1State] value in synth1State.cutoff = value }),
            .init(id: .s1Resonance, read: { [synth1State] in synth1State.resonance }, write: { [synth1State] value in synth1State.resonance = value }),
            .init(id: .s1EnvMod, read: { [synth1State] in synth1State.envMod }, write: { [synth1State] value in synth1State.envMod = value }),
            .init(id: .s1Decay, read: { [synth1State] in synth1State.decay }, write: { [synth1State] value in synth1State.decay = value }),
            .init(id: .s1Accent, read: { [synth1State] in synth1State.accent }, write: { [synth1State] value in synth1State.accent = value }),
            .init(id: .s1Waveform, read: { [synth1State] in synth1State.waveform == .square ? 1 : 0 }, write: { [synth1State] value in synth1State.waveform = value > 0.5 ? .square : .sawtooth }),
            .init(id: .s1Volume, read: { [synth1State] in synth1State.volume }, write: { [synth1State] value in synth1State.volume = value }),
            .init(id: .s1Pan, read: { [synth1State] in synth1State.pan }, write: { [synth1State] value in synth1State.pan = value }),
            .init(id: .s1DelaySend, read: { [synth1State] in synth1State.delaySend }, write: { [synth1State] value in synth1State.delaySend = value }),
            .init(id: .s1IsMixOn, read: { [synth1State] in synth1State.isMixOn ? 1 : 0 }, write: { [synth1State] value in synth1State.isMixOn = value > 0.5 }),
            .init(id: .s1DistOn, read: { [synth1State] in synth1State.distOn ? 1 : 0 }, write: { [synth1State] value in synth1State.distOn = value > 0.5 }),
            .init(id: .s1PcfOn, read: { [synth1State] in synth1State.pcfOn ? 1 : 0 }, write: { [synth1State] value in synth1State.pcfOn = value > 0.5 }),
            .init(id: .s1CompOn, read: { [synth1State] in synth1State.compOn ? 1 : 0 }, write: { [synth1State] value in synth1State.compOn = value > 0.5 }),
            .init(id: .s2Tune, read: { [synth2State] in synth2State.tune }, write: { [synth2State] value in synth2State.tune = value }),
            .init(id: .s2Cutoff, read: { [synth2State] in synth2State.cutoff }, write: { [synth2State] value in synth2State.cutoff = value }),
            .init(id: .s2Resonance, read: { [synth2State] in synth2State.resonance }, write: { [synth2State] value in synth2State.resonance = value }),
            .init(id: .s2EnvMod, read: { [synth2State] in synth2State.envMod }, write: { [synth2State] value in synth2State.envMod = value }),
            .init(id: .s2Decay, read: { [synth2State] in synth2State.decay }, write: { [synth2State] value in synth2State.decay = value }),
            .init(id: .s2Accent, read: { [synth2State] in synth2State.accent }, write: { [synth2State] value in synth2State.accent = value }),
            .init(id: .s2Waveform, read: { [synth2State] in synth2State.waveform == .square ? 1 : 0 }, write: { [synth2State] value in synth2State.waveform = value > 0.5 ? .square : .sawtooth }),
            .init(id: .s2Volume, read: { [synth2State] in synth2State.volume }, write: { [synth2State] value in synth2State.volume = value }),
            .init(id: .s2Pan, read: { [synth2State] in synth2State.pan }, write: { [synth2State] value in synth2State.pan = value }),
            .init(id: .s2DelaySend, read: { [synth2State] in synth2State.delaySend }, write: { [synth2State] value in synth2State.delaySend = value }),
            .init(id: .s2IsMixOn, read: { [synth2State] in synth2State.isMixOn ? 1 : 0 }, write: { [synth2State] value in synth2State.isMixOn = value > 0.5 }),
            .init(id: .s2DistOn, read: { [synth2State] in synth2State.distOn ? 1 : 0 }, write: { [synth2State] value in synth2State.distOn = value > 0.5 }),
            .init(id: .s2PcfOn, read: { [synth2State] in synth2State.pcfOn ? 1 : 0 }, write: { [synth2State] value in synth2State.pcfOn = value > 0.5 }),
            .init(id: .s2CompOn, read: { [synth2State] in synth2State.compOn ? 1 : 0 }, write: { [synth2State] value in synth2State.compOn = value > 0.5 }),
            .init(id: .d8LtIsConga, read: { [tr808State] in tr808State.ltIsConga ? 1 : 0 }, write: { [tr808State] value in tr808State.ltIsConga = value > 0.5 }),
            .init(id: .d8MtIsConga, read: { [tr808State] in tr808State.mtIsConga ? 1 : 0 }, write: { [tr808State] value in tr808State.mtIsConga = value > 0.5 }),
            .init(id: .d8HtIsConga, read: { [tr808State] in tr808State.htIsConga ? 1 : 0 }, write: { [tr808State] value in tr808State.htIsConga = value > 0.5 }),
            .init(id: .d8RsIsClaves, read: { [tr808State] in tr808State.rsIsClaves ? 1 : 0 }, write: { [tr808State] value in tr808State.rsIsClaves = value > 0.5 }),
            .init(id: .d8CpIsMaracas, read: { [tr808State] in tr808State.cpIsMaracas ? 1 : 0 }, write: { [tr808State] value in tr808State.cpIsMaracas = value > 0.5 }),
            .init(id: .d8AccentLevel, read: { [tr808State] in tr808State.accentLevel }, write: { [tr808State] value in tr808State.accentLevel = value }),
            .init(id: .d8BdTone, read: { [tr808State] in tr808State.bdTone }, write: { [tr808State] value in tr808State.bdTone = value }),
            .init(id: .d8BdDecay, read: { [tr808State] in tr808State.bdDecay }, write: { [tr808State] value in tr808State.bdDecay = value }),
            .init(id: .d8BdLevel, read: { [tr808State] in tr808State.bdLevel }, write: { [tr808State] value in tr808State.bdLevel = value }),
            .init(id: .d8SdTune, read: { [tr808State] in tr808State.sdTune }, write: { [tr808State] value in tr808State.sdTune = value }),
            .init(id: .d8SdSnappy, read: { [tr808State] in tr808State.sdSnappy }, write: { [tr808State] value in tr808State.sdSnappy = value }),
            .init(id: .d8SdLevel, read: { [tr808State] in tr808State.sdLevel }, write: { [tr808State] value in tr808State.sdLevel = value }),
            .init(id: .d8LtTune, read: { [tr808State] in tr808State.ltTune }, write: { [tr808State] value in tr808State.ltTune = value }),
            .init(id: .d8LtLevel, read: { [tr808State] in tr808State.ltLevel }, write: { [tr808State] value in tr808State.ltLevel = value }),
            .init(id: .d8MtTune, read: { [tr808State] in tr808State.mtTune }, write: { [tr808State] value in tr808State.mtTune = value }),
            .init(id: .d8MtLevel, read: { [tr808State] in tr808State.mtLevel }, write: { [tr808State] value in tr808State.mtLevel = value }),
            .init(id: .d8HtTune, read: { [tr808State] in tr808State.htTune }, write: { [tr808State] value in tr808State.htTune = value }),
            .init(id: .d8HtLevel, read: { [tr808State] in tr808State.htLevel }, write: { [tr808State] value in tr808State.htLevel = value }),
            .init(id: .d8RsLevel, read: { [tr808State] in tr808State.rsLevel }, write: { [tr808State] value in tr808State.rsLevel = value }),
            .init(id: .d8CpLevel, read: { [tr808State] in tr808State.cpLevel }, write: { [tr808State] value in tr808State.cpLevel = value }),
            .init(id: .d8CbLevel, read: { [tr808State] in tr808State.cbLevel }, write: { [tr808State] value in tr808State.cbLevel = value }),
            .init(id: .d8CyTone, read: { [tr808State] in tr808State.cyTone }, write: { [tr808State] value in tr808State.cyTone = value }),
            .init(id: .d8CyDecay, read: { [tr808State] in tr808State.cyDecay }, write: { [tr808State] value in tr808State.cyDecay = value }),
            .init(id: .d8CyLevel, read: { [tr808State] in tr808State.cyLevel }, write: { [tr808State] value in tr808State.cyLevel = value }),
            .init(id: .d8OhDecay, read: { [tr808State] in tr808State.ohDecay }, write: { [tr808State] value in tr808State.ohDecay = value }),
            .init(id: .d8OhLevel, read: { [tr808State] in tr808State.ohLevel }, write: { [tr808State] value in tr808State.ohLevel = value }),
            .init(id: .d8ChLevel, read: { [tr808State] in tr808State.chLevel }, write: { [tr808State] value in tr808State.chLevel = value }),
            .init(id: .d8Volume, read: { [tr808State] in tr808State.volume }, write: { [tr808State] value in tr808State.volume = value }),
            .init(id: .d8Pan, read: { [tr808State] in tr808State.pan }, write: { [tr808State] value in tr808State.pan = value }),
            .init(id: .d8DelaySend, read: { [tr808State] in tr808State.delaySend }, write: { [tr808State] value in tr808State.delaySend = value }),
            .init(id: .d8IsMixOn, read: { [tr808State] in tr808State.isMixOn ? 1 : 0 }, write: { [tr808State] value in tr808State.isMixOn = value > 0.5 }),
            .init(id: .d8DistOn, read: { [tr808State] in tr808State.distOn ? 1 : 0 }, write: { [tr808State] value in tr808State.distOn = value > 0.5 }),
            .init(id: .d8PcfOn, read: { [tr808State] in tr808State.pcfOn ? 1 : 0 }, write: { [tr808State] value in tr808State.pcfOn = value > 0.5 }),
            .init(id: .d8CompOn, read: { [tr808State] in tr808State.compOn ? 1 : 0 }, write: { [tr808State] value in tr808State.compOn = value > 0.5 }),
            .init(id: .d9AccentLevel, read: { [tr909State] in tr909State.accentLevel }, write: { [tr909State] value in tr909State.accentLevel = value }),
            .init(id: .d9FlamTime, read: { [tr909State] in tr909State.flamTime }, write: { [tr909State] value in tr909State.flamTime = value }),
            .init(id: .d9Bdtune, read: { [tr909State] in tr909State.bdtune }, write: { [tr909State] value in tr909State.bdtune = value }),
            .init(id: .d9BdAttack, read: { [tr909State] in tr909State.bdAttack }, write: { [tr909State] value in tr909State.bdAttack = value }),
            .init(id: .d9BdDecay, read: { [tr909State] in tr909State.bdDecay }, write: { [tr909State] value in tr909State.bdDecay = value }),
            .init(id: .d9BdLevel, read: { [tr909State] in tr909State.bdLevel }, write: { [tr909State] value in tr909State.bdLevel = value }),
            .init(id: .d9SdTune, read: { [tr909State] in tr909State.sdTune }, write: { [tr909State] value in tr909State.sdTune = value }),
            .init(id: .d9SdTone, read: { [tr909State] in tr909State.sdTone }, write: { [tr909State] value in tr909State.sdTone = value }),
            .init(id: .d9SdSnappy, read: { [tr909State] in tr909State.sdSnappy }, write: { [tr909State] value in tr909State.sdSnappy = value }),
            .init(id: .d9SdLevel, read: { [tr909State] in tr909State.sdLevel }, write: { [tr909State] value in tr909State.sdLevel = value }),
            .init(id: .d9LtTune, read: { [tr909State] in tr909State.ltTune }, write: { [tr909State] value in tr909State.ltTune = value }),
            .init(id: .d9LtDecay, read: { [tr909State] in tr909State.ltDecay }, write: { [tr909State] value in tr909State.ltDecay = value }),
            .init(id: .d9LtLevel, read: { [tr909State] in tr909State.ltLevel }, write: { [tr909State] value in tr909State.ltLevel = value }),
            .init(id: .d9MtTune, read: { [tr909State] in tr909State.mtTune }, write: { [tr909State] value in tr909State.mtTune = value }),
            .init(id: .d9MtDecay, read: { [tr909State] in tr909State.mtDecay }, write: { [tr909State] value in tr909State.mtDecay = value }),
            .init(id: .d9MtLevel, read: { [tr909State] in tr909State.mtLevel }, write: { [tr909State] value in tr909State.mtLevel = value }),
            .init(id: .d9HtTune, read: { [tr909State] in tr909State.htTune }, write: { [tr909State] value in tr909State.htTune = value }),
            .init(id: .d9HtDecay, read: { [tr909State] in tr909State.htDecay }, write: { [tr909State] value in tr909State.htDecay = value }),
            .init(id: .d9HtLevel, read: { [tr909State] in tr909State.htLevel }, write: { [tr909State] value in tr909State.htLevel = value }),
            .init(id: .d9RsLevel, read: { [tr909State] in tr909State.rsLevel }, write: { [tr909State] value in tr909State.rsLevel = value }),
            .init(id: .d9CpLevel, read: { [tr909State] in tr909State.cpLevel }, write: { [tr909State] value in tr909State.cpLevel = value }),
            .init(id: .d9ChDecay, read: { [tr909State] in tr909State.chDecay }, write: { [tr909State] value in tr909State.chDecay = value }),
            .init(id: .d9OhDecay, read: { [tr909State] in tr909State.ohDecay }, write: { [tr909State] value in tr909State.ohDecay = value }),
            .init(id: .d9HhLevel, read: { [tr909State] in tr909State.hhLevel }, write: { [tr909State] value in tr909State.hhLevel = value }),
            .init(id: .d9CcTune, read: { [tr909State] in tr909State.ccTune }, write: { [tr909State] value in tr909State.ccTune = value }),
            .init(id: .d9CcLevel, read: { [tr909State] in tr909State.ccLevel }, write: { [tr909State] value in tr909State.ccLevel = value }),
            .init(id: .d9RcTune, read: { [tr909State] in tr909State.rcTune }, write: { [tr909State] value in tr909State.rcTune = value }),
            .init(id: .d9RcLevel, read: { [tr909State] in tr909State.rcLevel }, write: { [tr909State] value in tr909State.rcLevel = value }),
            .init(id: .d9Volume, read: { [tr909State] in tr909State.volume }, write: { [tr909State] value in tr909State.volume = value }),
            .init(id: .d9Pan, read: { [tr909State] in tr909State.pan }, write: { [tr909State] value in tr909State.pan = value }),
            .init(id: .d9DelaySend, read: { [tr909State] in tr909State.delaySend }, write: { [tr909State] value in tr909State.delaySend = value }),
            .init(id: .d9IsMixOn, read: { [tr909State] in tr909State.isMixOn ? 1 : 0 }, write: { [tr909State] value in tr909State.isMixOn = value > 0.5 }),
            .init(id: .d9DistOn, read: { [tr909State] in tr909State.distOn ? 1 : 0 }, write: { [tr909State] value in tr909State.distOn = value > 0.5 }),
            .init(id: .d9PcfOn, read: { [tr909State] in tr909State.pcfOn ? 1 : 0 }, write: { [tr909State] value in tr909State.pcfOn = value > 0.5 }),
            .init(id: .d9CompOn, read: { [tr909State] in tr909State.compOn ? 1 : 0 }, write: { [tr909State] value in tr909State.compOn = value > 0.5 }),
            .init(id: .fxMasterVolume, read: { [fxState] in fxState.masterVolume }, write: { [fxState] value in fxState.masterVolume = value }),
            .init(id: .fxMasterCompOn, read: { [fxState] in fxState.masterCompOn ? 1 : 0 }, write: { [fxState] value in fxState.masterCompOn = value > 0.5 }),
            .init(id: .fxPcfOn, read: { [fxState] in fxState.pcfOn ? 1 : 0 }, write: { [fxState] value in fxState.pcfOn = value > 0.5 }),
            .init(id: .fxPcfPattern, read: { [fxState] in Float(fxState.pcfPattern) }, write: { [fxState] value in fxState.pcfPattern = Int(value) }),
            .init(id: .fxPcfIsBP, read: { [fxState] in fxState.pcfIsBP ? 1 : 0 }, write: { [fxState] value in fxState.pcfIsBP = value > 0.5 }),
            .init(id: .fxPcfFreq, read: { [fxState] in fxState.pcfFreq }, write: { [fxState] value in fxState.pcfFreq = value }),
            .init(id: .fxPcfQ, read: { [fxState] in fxState.pcfQ }, write: { [fxState] value in fxState.pcfQ = value }),
            .init(id: .fxPcfAmt, read: { [fxState] in fxState.pcfAmt }, write: { [fxState] value in fxState.pcfAmt = value }),
            .init(id: .fxPcfDec, read: { [fxState] in fxState.pcfDec }, write: { [fxState] value in fxState.pcfDec = value }),
            .init(id: .fxDelayOn, read: { [fxState] in fxState.delayOn ? 1 : 0 }, write: { [fxState] value in fxState.delayOn = value > 0.5 }),
            .init(id: .fxDelaySteps, read: { [fxState] in Float(fxState.delaySteps) }, write: { [fxState] value in fxState.delaySteps = Int(value) }),
            .init(id: .fxDelayIsTriplet, read: { [fxState] in fxState.delayIsTriplet ? 1 : 0 }, write: { [fxState] value in fxState.delayIsTriplet = value > 0.5 }),
            .init(id: .fxDelayFeedback, read: { [fxState] in fxState.delayFeedback }, write: { [fxState] value in fxState.delayFeedback = value }),
            .init(id: .fxDelayPan, read: { [fxState] in fxState.delayPan }, write: { [fxState] value in fxState.delayPan = value }),
            .init(id: .fxDistOn, read: { [fxState] in fxState.distOn ? 1 : 0 }, write: { [fxState] value in fxState.distOn = value > 0.5 }),
            .init(id: .fxDistAmount, read: { [fxState] in fxState.distAmount }, write: { [fxState] value in fxState.distAmount = value }),
            .init(id: .fxDistShape, read: { [fxState] in fxState.distShape }, write: { [fxState] value in fxState.distShape = value }),
            .init(id: .fxCompOn, read: { [fxState] in fxState.compOn ? 1 : 0 }, write: { [fxState] value in fxState.compOn = value > 0.5 }),
            .init(id: .fxCompRatio, read: { [fxState] in fxState.compRatio }, write: { [fxState] value in fxState.compRatio = value }),
            .init(id: .fxCompThres, read: { [fxState] in fxState.compThres }, write: { [fxState] value in fxState.compThres = value }),
            .init(id: .tempo, read: { [clock] in Float(clock.bpm) }, write: { [clock] value in clock.bpm = Double(value) }),
            .init(id: .shuffle, read: { [clock] in clock.shuffle }, write: { [clock] value in clock.shuffle = value }),
        ]
    }
    func customPCFParameterBindings() -> [RackParameterBinding] {
        ParameterID.customPCFIDs.map { id in
            .init(id: id, read: { [fxState] in fxState.pcfConfiguration.parameterValue(id) },
                  write: { [fxState] value in fxState.pcfConfiguration.setParameter(id, value: value) })
        }
    }
    func linnDrumParameterBindings() -> [RackParameterBinding] {
        ParameterID.linnDrumIDs.map { id in
            .init(id: id, read: { [tr909State] in tr909State.linnDrumPatch.parameterValue(id) ?? 0 },
                  write: { [tr909State] value in
                      var patch = tr909State.linnDrumPatch
                      patch.setParameter(id, value: value)
                      tr909State.linnDrumPatch = patch
                  })
        }
    }
    func songDocument(title: String, pcfConfiguration: PCFConfiguration? = nil) -> RackSongDocument {
        var document = RackSongDocument(title: title, patterns303One: synth1State.patterns, patterns303Two: synth2State.patterns,
              patterns808: tr808State.patterns, patterns909: tr909State.patterns,
              selections: [synth1State.activePatternIndex, synth2State.activePatternIndex, tr808State.activePatternIndex, tr909State.activePatternIndex],
              parameters: parameterBindings().map { .init(address: UInt32($0.id.nativeParameter!.rawValue), value: $0.read()) })
        if loadedModIDs.contains(where: { $0 != nil }) { document.drumKitIDs = loadedModIDs }
        if synth1State.synthPatch != SynthPatch() || synth2State.synthPatch != SynthPatch() { document.synthPatches = [synth1State.synthPatch, synth2State.synthPatch] }
        if tr909State.linnDrumPatch != LinnDrumPatch() { document.linnDrumPatch = tr909State.linnDrumPatch }
        let configuration = pcfConfiguration ?? fxState.pcfConfiguration
        if configuration != PCFConfiguration() {
            document.pcfConfiguration = configuration; document.version = 4
        }
        document.mixerConfiguration=mixerState.configuration
        if document.mixerConfiguration != nil { document.version=max(document.version,5) }
        document.arrangement = persistedSongArrangement
        if document.arrangement != nil { document.version = max(document.version, 6) }
        do { document.automation = try automationState.session.snapshotForSaving() }
        catch {
            document.automation = automationState.session.synchronize().document
            recordingError = error.localizedDescription
        }
        if document.automation != nil { document.version = max(document.version, 7) }
        return document
    }
    func restoreSong(_ document: RackSongDocument, preservingHostTransport: Bool = false, preservingSampleLibrary: Bool = false) throws {
        try document.validate()
        if document.pcfConfiguration?.mode == .custom && soundEngineBackend != .cxxDirect { throw RackDocumentError.invalid("Custom-PCF benötigt die native Engine.") }
        if preservingHostTransport || preservingSampleLibrary { loadedModIDs = document.drumKitIDs ?? [nil, nil] }
        else { try restoreBuiltinKits(document.drumKitIDs ?? [nil, nil]) }
        if !preservingHostTransport { try automationState.session.load(document.automation) }
        automationState.synchronize()
        let oldSource: ParameterChangeSource = preservingHostTransport ? .playback : .restore
        controller.withParameterSource(oldSource) {
        soloState.reset()
        let bindings = parameterBindings()
        let values = Dictionary(uniqueKeysWithValues: document.parameters.map { ($0.address, $0.value) })
        if !preservingHostTransport { stopPlayback() }
        restoreMixer(document.mixerConfiguration)
        songState.load(document.arrangement ?? SongArrangement())
        synth1State.patterns = document.patterns303One; synth2State.patterns = document.patterns303Two
        tr808State.patterns = document.patterns808; tr909State.patterns = document.patterns909
        synth1State.selectedBank = document.selections[0] / 8; synth1State.selectedPatternInBank = document.selections[0] % 8
        synth2State.selectedBank = document.selections[1] / 8; synth2State.selectedPatternInBank = document.selections[1] % 8
        tr808State.selectedBank = document.selections[2] / 8; tr808State.selectedPatternInBank = document.selections[2] % 8
        tr909State.selectedBank = document.selections[3] / 8; tr909State.selectedPatternInBank = document.selections[3] % 8
        // Reset destinations before restore; compressor mutual exclusion remains enabled.
        synth1State.pcfOn = false; synth2State.pcfOn = false; tr808State.pcfOn = false; tr909State.pcfOn = false
        synth1State.compOn = false; synth2State.compOn = false; tr808State.compOn = false; tr909State.compOn = false; fxState.masterCompOn = false
        withSynthControlRestore(units: [0, 1]) {
            synth1State.synthPatch = document.synthPatches?[0] ?? SynthPatch(); synth2State.synthPatch = document.synthPatches?[1] ?? SynthPatch()
            tr909State.linnDrumPatch = document.linnDrumPatch ?? LinnDrumPatch()
            for binding in bindings { binding.write(values[UInt32(binding.id.nativeParameter!.rawValue)]!) }
        }
        fxState.pcfConfiguration = document.pcfConfiguration ?? PCFConfiguration()
        documentTitle = document.title
        if !preservingHostTransport { publishPatterns() }
        }
    }
    func patternDocument(unit: Int) -> RackPatternDocument {
        switch unit {
        case 0: return .init(bass: synth1State.currentPattern)
        case 1: return .init(bass: synth2State.currentPattern)
        case 2: return .init(drum808: tr808State.currentPattern)
        default: return .init(drum909: tr909State.currentPattern)
        }
    }
    func restorePattern(_ document: RackPatternDocument, unit: Int) throws {
        try document.validate()
        switch unit {
        case 0 where document.bass != nil: synth1State.patterns[synth1State.activePatternIndex] = document.bass!
        case 1 where document.bass != nil: synth2State.patterns[synth2State.activePatternIndex] = document.bass!
        case 2 where document.drum808 != nil: tr808State.patterns[tr808State.activePatternIndex] = document.drum808!
        case 3 where document.drum909 != nil: tr909State.patterns[tr909State.activePatternIndex] = document.drum909!
        default: throw RackDocumentError.invalid("Das Pattern gehört zu einem anderen Instrumententyp.")
        }
    }
}
