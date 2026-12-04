import AVFoundation
import AudioToolbox
import RealtimeSupport

/// Each instance owns its renderer, controls, samples, and serialized song.
@objc(RedbirdRackAudioUnit) public final class RackAudioUnit: AUAudioUnit {
    public static let componentDescription = AudioComponentDescription(componentType: kAudioUnitType_MusicDevice, componentSubType: 0x72623338, componentManufacturer: 0x52427264, componentFlags: 0, componentFlagsMask: 0)
    let renderer: AudioUnitRenderer
    public let automationSession: AutomationHostSession
    public var kernel: RenderKernel { renderer.kernel }
    public var automationRuntime: AutomationRuntime { kernel.automationRuntime }
    public var sampleURLs: [Int: URL] = [:]
    public private(set) var stateError: String?
    private static let busNames: [String] = [
        "Master Mix / FX Return",
        "Synth 1",
        "Synth 2",
        "TR-808 Full Mix",
        "TR-808 Kick",
        "TR-808 Snare & Clap",
        "TR-808 Toms & Perc",
        "TR-808 Hats & Cymbal",
        "TR-909 Full Mix",
        "TR-909 Kick",
        "TR-909 Snare & Clap",
        "TR-909 Toms",
        "TR-909 Hats & Cymbals"
    ]
    private var outputBussesArray: [AUAudioUnitBus] = []
    public var bus: AUAudioUnitBus { outputBussesArray.first! }
    private var buses: AUAudioUnitBusArray!
    private var inputs: AUAudioUnitBusArray!
    private let hostLock = NSRecursiveLock()
    private var song: RackSongDocument
    private var preparedSamples: PreparedSampleLibrary?
    public var stateRestored: ((RackSongDocument) -> Void)?
    public var midiTarget: Int {
        get { Int(rt_au_route_load(renderer.controls) & 3) }
        set { let old = rt_au_route_load(renderer.controls); rt_au_route_store(renderer.controls, (old & ~3) | UInt32(max(0,min(3,newValue)))) }
    }
    public var midiChannel: Int {
        get { Int((rt_au_route_load(renderer.controls) >> 8) & 31) }
        set { let old = rt_au_route_load(renderer.controls); rt_au_route_store(renderer.controls, (old & 3) | UInt32(max(0,min(16,newValue))) << 8) }
    }
    public override init(componentDescription: AudioComponentDescription, options: AudioComponentInstantiationOptions = []) throws {
        let renderer = AudioUnitRenderer()
        self.renderer = renderer
        automationSession = AutomationHostSession(runtime: renderer.kernel.automationRuntime)
        song = Self.emptySong()
        try super.init(componentDescription: componentDescription, options: options)
        maximumFramesToRender = 512
        let defaultFormat = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        outputBussesArray = try (0..<Self.busNames.count).map { i in
            let b = try RackOutputBus(format: defaultFormat)
            b.maximumChannelCount = 2
            b.name = Self.busNames[i]
            return b
        }
        buses = AUAudioUnitBusArray(audioUnit: self, busType: .output, busses: outputBussesArray)
        inputs = AUAudioUnitBusArray(audioUnit: self, busType: .input, busses: [])
        let parameters = ParameterID.allCases.map { id -> AUParameter in
            let range = id.auRange
            var flags: AudioUnitParameterOptions = [.flag_IsReadable, .flag_IsWritable]
            if id.isExclusiveRoute { flags.insert(.flag_IsGlobalMeta) }
            return AUParameterTree.createParameter(withIdentifier: String(describing: id), name: String(describing: id), address: id.audioUnitAddress,
                min: range.lowerBound, max: range.upperBound, unit: id == .tempo ? .BPM : .generic, unitName: nil,
                flags: flags, valueStrings: nil, dependentParameters: nil)
        }
        parameterTree = AUParameterTree.createTree(withChildren: parameters)
        let context = renderer
        parameterTree?.implementorValueObserver = { p, value in
            guard p.address < 0x8000, let id = ParameterID(rawValue: UInt32(bitPattern: context.addresses[Int(p.address)])), let v = id.auValidated(value) else { return }
            context.storeParameter(id, value: v, dirty: true)
        }
        parameterTree?.implementorValueProvider = { p in
            guard p.address < 0x8000, let id = ParameterID(rawValue: UInt32(bitPattern: context.addresses[Int(p.address)])) else { return 0 }
            return context.controlValue(id)
        }
        for id in ParameterID.allCases where id != .mixerEnabled && id.mixerLocation == nil {
            parameterTree?.parameter(withAddress: id.audioUnitAddress)?.value = id.auDefault
        }
        renderer.publishMixer(song.mixerConfiguration)

    }
    public override var outputBusses: AUAudioUnitBusArray { buses }
    public override var inputBusses: AUAudioUnitBusArray { inputs }
    public override var latency: TimeInterval { 0 }
    public override var canProcessInPlace: Bool { false }
    public override var virtualMIDICableCount: Int { 1 }
    public func parameterValue(_ id: ParameterID) -> Float { renderer.controlValue(id) }
    public func setParameter(_ id: ParameterID, value: Float) {
        guard let v = id.auValidated(value) else { return }
        parameterTree?.parameter(withAddress: id.audioUnitAddress)?.value = v
    }
    /// One bounded, coherent batch; never submitted as thirteen independent render changes.
    @discardableResult public func setMixerConfiguration(_ configuration: MixerConfiguration?) -> Bool {
        guard configuration?.isValid != false else { return false }
        hostLock.lock(); defer { hostLock.unlock() }
        renderer.publishMixer(configuration)
        song.mixerConfiguration = configuration
        if configuration != nil { song.version = max(5, song.version) }
        // Non-render notifications keep host parameter observers and automation displays in sync.
        if let configuration {
            for id in ParameterID.mixerMixIDs {
                parameterTree?.parameter(withAddress: id.audioUnitAddress)?.value = configuration.parameterValue(id) ?? 1
            }
        }
        parameterTree?.parameter(withAddress: ParameterID.mixerEnabled.audioUnitAddress)?.value = configuration == nil ? 0 : 1
        return true
    }
    private func capturedMixerConfiguration() -> MixerConfiguration? {
        guard parameterValue(.mixerEnabled) >= 0.5 else { return nil }
        var configuration = MixerConfiguration()
        for id in ParameterID.mixerMixIDs { configuration.setParameter(id, value: parameterValue(id)) }
        return configuration
    }
    /// Temporary monitor state survives editor closure, but is never serialized.
    public func setSoloMask(_ mask: UInt32) { rt_au_solo_store(renderer.controls, mask) }
    public var currentSampleURLs: [Int: URL] {
        hostLock.lock(); defer { hostLock.unlock() }
        return preparedSamples?.sourceURLs ?? (try? resolvedSampleURLs(for: song)) ?? [:]
    }
    public func updateActiveSubBusses() {
        var mask: UInt32 = 0
        for i in 1..<outputBussesArray.count {
            if outputBussesArray[i].isEnabled {
                mask |= (1 << i)
            }
        }
        renderer.activeSubBusMask = mask
    }
    public override func allocateRenderResources() throws {
        hostLock.lock(); defer { hostLock.unlock() }
        let mainBus = outputBussesArray[0]
        guard mainBus.format.channelCount == 2, !mainBus.format.isInterleaved, mainBus.format.commonFormat == .pcmFormatFloat32, maximumFramesToRender <= 4096 else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(kAudioUnitErr_FormatNotSupported)) }
        let mixer = capturedMixerConfiguration()
        renderer.close()
        try automationSession.replaceRuntime(automationRuntime)
        renderer.resetMixerReader()
        renderer.publishMixer(mixer)
        let samples = try prepareSamples(urls: resolvedSampleURLs(for: song))
        try kernel.prepare(configuration: .init(sampleRate: mainBus.format.sampleRate, maxFrames: Int(maximumFramesToRender)), samples: samples)
        preparedSamples = samples
        renderer.maximumFrames = Int(maximumFramesToRender); renderer.sampleRate = mainBus.format.sampleRate
        renderer.transport = transportStateBlock; renderer.musicalContext = musicalContextBlock
        renderer.expectedSampleTime = nil; renderer.hostPlaying = false
        updateActiveSubBusses()
        try publish(song)
        for id in ParameterID.allCases where id != .mixerEnabled && id.mixerLocation == nil { rt_au_store(renderer.controls, id.rawValue, parameterValue(id), true) }
        try super.allocateRenderResources()
        rt_callback_open(kernel.mailbox.handle)
    }
    public override func deallocateRenderResources() {
        hostLock.lock(); defer { hostLock.unlock() }
        renderer.close(); renderer.resetNotes(); _ = kernel.mailbox.requestStop()
        do { try automationSession.replaceRuntime(automationRuntime) }
        catch { stateError = error.localizedDescription }
        super.deallocateRenderResources()
    }
    public override var internalRenderBlock: AUInternalRenderBlock {
        let context = renderer
        return { flags, time, frames, bus, output, events, _ in
            context.render(flags: flags, time: time, frames: frames, bus: bus, output: output, events: events)
        }
    }
    public override var fullState: [String: Any]? {
        get {
            hostLock.lock(); defer { hostLock.unlock() }
            var current = song
            current.parameters = current.parameters.map { p in
                guard let id = ParameterID.allCases.first(where: { $0.nativeParameter.map { UInt32($0.rawValue) } == p.address }) else { return p }
                return StoredParameter(address: p.address, value: id.auSongValue(parameterValue(id)))
            }
            var patches = current.synthPatches ?? [SynthPatch(), SynthPatch()]
            for i in 0..<2 {
                let base = i == 0 ? ParameterID.s1Engine.rawValue : ParameterID.s2Engine.rawValue
                patches[i].kind = SynthEngineKind(rawValue: Int(rt_au_load(renderer.controls, base))) ?? .tb303
                patches[i].attack = rt_au_load(renderer.controls, base+1); patches[i].release = rt_au_load(renderer.controls, base+2)
                patches[i].sustain = rt_au_load(renderer.controls, base+3); patches[i].shape = rt_au_load(renderer.controls, base+4)
                patches[i].spread = rt_au_load(renderer.controls, base+5); patches[i].motion = rt_au_load(renderer.controls, base+6)
            }
            var pcf = current.pcfConfiguration ?? PCFConfiguration()
            for id in ParameterID.customPCFIDs { pcf.setParameter(id, value: parameterValue(id)) }
            if pcf != PCFConfiguration() || current.pcfConfiguration != nil { current.pcfConfiguration = pcf; current.version = max(4, current.version) }
            var linn = current.linnDrumPatch ?? LinnDrumPatch()
            for id in ParameterID.linnDrumIDs { linn.setParameter(id, value: parameterValue(id)) }
            current.linnDrumPatch = linn == LinnDrumPatch() ? nil : linn
            current.mixerConfiguration = capturedMixerConfiguration()
            if current.mixerConfiguration != nil { current.version = max(5, current.version) }
            if current.arrangement != nil { current.version = max(6, current.version) }
            current.synthPatches = patches
            current = capturingAutomation(in: current)
            song = current
            var result = super.fullState ?? [:]
            result["rackSong"] = try? RackDocumentCodec.encode(current)
            result["auParameters"] = Dictionary(uniqueKeysWithValues: ParameterID.allCases.map { (String($0.audioUnitAddress), parameterValue($0)) })
            result["midiTarget"] = midiTarget; result["midiChannel"] = midiChannel
            return result
        }
        set {
            guard let state = newValue, let data = state["rackSong"] as? Data else { return }
            do {
                let restored = try RackDocumentCodec.decodeSong(data)
                try restore(restored, values: state["auParameters"] as? [String: Float])
                midiTarget = state["midiTarget"] as? Int ?? 0; midiChannel = state["midiChannel"] as? Int ?? 0
                stateRestored?(currentSong())
                stateError = nil
            } catch { stateError = error.localizedDescription }
        }
    }
    public override var fullStateForDocument: [String: Any]? {
        get { fullState }
        set { fullState = newValue }
    }
    public func updateSongDocument(_ document: RackSongDocument) {
        hostLock.lock(); defer { hostLock.unlock() }
        song = document
        try? publish(document)
    }
    /// Host/UI-only complete arrangement publication under the AU state lock.
    @discardableResult public func setSongArrangement(_ arrangement: SongArrangement?) -> Bool {
        guard arrangement?.isValid ?? true else { return false }
        hostLock.lock(); defer { hostLock.unlock() }
        var updated = song
        updated.arrangement = arrangement
        if arrangement != nil { updated.version = max(6, updated.version) }
        do {
            try publish(updated)
            song = updated
            return true
        } catch { return false }
    }
    public func publishEditorRack(_ rack: inout RackPatternSnapshot) -> Bool {
        hostLock.lock(); defer { hostLock.unlock() }
        updateSongRevision(song.arrangement)
        rack.setSongArrangement(song.arrangement)
        rack.storage.song.revision = songPublicationRevision
        return kernel.mailbox.publishPatternSnapshot(&rack) != nil
    }
    public func currentSong() -> RackSongDocument {
        hostLock.lock(); defer { hostLock.unlock() }
        return capturingAutomation(in: song)
    }
    private func capturingAutomation(in document: RackSongDocument) -> RackSongDocument {
        var result = document
        do { result.automation = try automationSession.snapshotForSaving() }
        catch { stateError = error.localizedDescription; result.automation = automationSession.synchronize().document }
        if result.automation != nil { result.version = max(7, result.version) }
        return result
    }
    public func replaceSamples(_ samples: PreparedSampleLibrary, unit: Int? = nil) throws {
        hostLock.lock(); defer { hostLock.unlock() }
        if renderResourcesAllocated && preparedSamples != nil && kernel.hotSwapSamples(samples, unit: unit) {
            preparedSamples = samples
            return
        }
        let mixer = capturedMixerConfiguration()
        renderer.close()
        try automationSession.replaceRuntime(automationRuntime)
        renderer.resetMixerReader()
        renderer.publishMixer(mixer)
        defer { if renderResourcesAllocated { rt_callback_open(kernel.mailbox.handle) } }
        let mainFormat = outputBussesArray[0].format
        try kernel.prepare(configuration: .init(sampleRate: mainFormat.sampleRate, maxFrames: Int(maximumFramesToRender)), samples: samples)
        preparedSamples = samples
        try publish(song)
        renderer.hostPlaying = false; renderer.expectedSampleTime = nil
        for id in ParameterID.allCases where id != .mixerEnabled && id.mixerLocation == nil { rt_au_store(renderer.controls, id.rawValue, parameterValue(id), true) }
    }
    private func restore(_ document: RackSongDocument, values: [String: Float]?) throws {
        // Validate/decode all data before touching the playing instance.
        if let values {
            for id in ParameterID.allCases {
                if let v = values[String(id.audioUnitAddress)], id.auValidated(v) != v { throw RackDocumentError.invalid("Ungültiger AU-Parameter.") }
            }
        }
        hostLock.lock(); defer { hostLock.unlock() }
        let kitMatch = document.drumKitIDs == song.drumKitIDs
        if renderResourcesAllocated && preparedSamples != nil && kitMatch {
            try automationSession.load(document.automation)
            setSoloMask(0)
            song = document
            try? publish(document)
            restoreParameters(document, values: values)
            return
        }
        let samples = try prepareSamples(urls: resolvedSampleURLs(for: document))
        renderer.close()
        defer { if renderResourcesAllocated { rt_callback_open(kernel.mailbox.handle) } }
        let mainFormat = outputBussesArray[0].format
        try kernel.prepare(configuration: .init(sampleRate: mainFormat.sampleRate, maxFrames: Int(maximumFramesToRender)), samples: samples)
        preparedSamples = samples; song = document
        try automationSession.load(document.automation)
        setSoloMask(0)
        renderer.hostPlaying = false; renderer.expectedSampleTime = nil
        renderer.resetNotes(); _ = kernel.mailbox.requestStop()
        try publish(document)
        renderer.resetMixerReader()
        restoreParameters(document, values: values)
    }
    private func restoreParameters(_ document: RackSongDocument, values: [String: Float]?) {
        var configuration = document.mixerConfiguration
        if let mode = values?[String(ParameterID.mixerEnabled.audioUnitAddress)] {
            if mode < 0.5 { configuration = nil }
            else if configuration == nil { configuration = MixerConfiguration() }
        }
        if configuration != nil {
            for id in ParameterID.mixerMixIDs {
                if let value = values?[String(id.audioUnitAddress)] { configuration?.setParameter(id, value: value) }
            }
        }
        renderer.publishMixer(configuration)
        song.mixerConfiguration = configuration
        if configuration != nil { song.version = max(5, song.version) }
        let linnPatch = document.linnDrumPatch ?? LinnDrumPatch()
        LinnDrumCatalog.preburnPatch(linnPatch)
        for id in ParameterID.allCases where id != .mixerEnabled && id.mixerLocation == nil {
            let stored = document.parameters.first { UInt64($0.address) == id.audioUnitAddress }?.value
            let v = values?[String(id.audioUnitAddress)]
                ?? (ParameterID.customPCFIDs.contains(id) ? (document.pcfConfiguration ?? PCFConfiguration()).parameterValue(id) : nil)
                ?? linnPatch.parameterValue(id)
                ?? stored
                ?? id.auDefault
            guard let value = id.auValidated(v) else { continue }
            parameterTree?.parameter(withAddress: id.audioUnitAddress)?.value = value
            renderer.storeParameter(id, value: value, dirty: true)
        }
    }

    private func resolvedSampleURLs(for document: RackSongDocument) throws -> [Int: URL] {
        var fallback = sampleURLs
        if fallback.isEmpty, let url = Bundle.main.url(forResource: "Redbird_Redbird", withExtension: "bundle"), let bundle = Bundle(url: url) {
            for id in 1000...1045 { fallback[id] = bundle.url(forResource: String(id), withExtension: nil, subdirectory: "Assets/Audio") }
        }
        var result = fallback
        for (i, kit) in (document.drumKitIDs ?? [nil, nil]).enumerated() {
            let family: InstrumentFamily = i == 0 ? .tr808 : .tr909
            if let kit, let uuid = UserDrumKits.uuid(for: kit) {
                let urls = try UserDrumKits.sampleURLs(for: uuid, family: family, fallback: fallback)
                for id in family.sampleIDs { result[id] = urls[id] }
            } else if let kit, let preset = BuiltinModCatalog.preset(id: kit) {
                let urls = try preset.sampleURLs(fallback: fallback)
                for id in family.sampleIDs { result[id] = urls[id] }
            }
        }
        return result
    }
    private static func emptySong() -> RackSongDocument {
        var document = RackSongDocument(title: "Untitled song", patterns303One: Array(repeating: .empty(), count: 32), patterns303Two: Array(repeating: .empty(), count: 32),
            patterns808: Array(repeating: TR808Pattern(), count: 32), patterns909: Array(repeating: TR909Pattern(), count: 32), selections: [0,0,0,0],
            parameters: ParameterID.allCases.compactMap { id in id.nativeParameter.map { StoredParameter(address: UInt32($0.rawValue), value: $0.defaultValue) } })
        document.mixerConfiguration = MixerConfiguration()
        document.version = 5
        return document
    }
    private var publicationRevision: UInt64 = 0
    private var songPublicationRevision: UInt64 = 0
    private var publishedArrangement: SongArrangement?
    private func updateSongRevision(_ arrangement: SongArrangement?) {
        if arrangement != publishedArrangement {
            songPublicationRevision &+= 1
            publishedArrangement = arrangement
        }
    }
    private func writeSong(_ arrangement: SongArrangement?, to rack: UnsafeMutablePointer<RTRackSnapshot>) {
        updateSongRevision(arrangement)
        rt_song_clear(rack)
        if let arrangement {
            for (unit, track) in arrangement.tracks.enumerated() {
                for (index, block) in track.enumerated() {
                    rt_song_set_block(rack, UInt32(unit), UInt32(index), block.id, UInt32(block.pattern), block.startBeat, block.durationBeats)
                }
            }
            rt_song_configure(rack, arrangement.mode == .song ? 1 : 0, arrangement.loop ? 1 : 0, arrangement.durationBeats)
        }
        rack.pointee.song.revision = songPublicationRevision
    }
    private func publish(_ document: RackSongDocument) throws {
        guard document.arrangement?.isValid ?? true else { throw RackDocumentError.invalid("Ungültiges Song-Arrangement.") }
        publicationRevision &+= 1
        // Heap storage keeps whole-rack Swift temporaries off small AU host stacks.
        let rack = rt_rack_create()!; defer { rt_rack_destroy(rack) }
        (document.pcfConfiguration ?? PCFConfiguration()).writeSteps(to: rack)
        writeSong(document.arrangement, to: rack)
        var noteOwners: [FixedSynthPattern] = []
        defer { withExtendedLifetime(noteOwners) {} }
        for slot in 0..<32 {
            for unit in 0..<4 {
                var fixed: FixedPattern
                if unit < 2 {
                    let p = (unit == 0 ? document.patterns303One : document.patterns303Two)[slot]
                    fixed = FixedPattern(length: p.stepCount, triplet: p.isTriplet)
                    fixed.setSynthLength(p)
                    fixed.engineOverride = p.engineOverride
                    for (i,s) in p.steps.enumerated() { fixed.setStep(i, midiNote: s.midiNoteNumber, accent: s.isAccent, slide: s.isSlide, rest: s.isRest, gate: s.gateFraction) }
                    let prepared = try FixedSynthPattern(pattern: p)
                    noteOwners.append(prepared)
                    var free = prepared.storage
                    rt_set_synth_pattern(rack, UInt32(unit), UInt32(slot), &free)
                } else if unit == 2 {
                    let p = document.patterns808[slot]; fixed = FixedPattern(length: p.stepCount, triplet: p.isTriplet)
                    for inst in 0..<12 { for step in 0..<64 { fixed.setHit(instrument: inst, step: step, value: p.steps[inst][step] ? 1 : 0) } }
                } else {
                    let p = document.patterns909[slot]; fixed = FixedPattern(length: p.stepCount, triplet: p.isTriplet)
                    for inst in 0..<12 { for step in 0..<64 { fixed.setHit(instrument: inst, step: step, value: p.steps[inst][step]) } }
                }
                fixed.storage.revision = publicationRevision
                rt_set_pattern(rack, UInt32(unit), UInt32(slot), &fixed.storage)
            }
        }
        for unit in 0..<4 { rt_set_selected(rack, UInt32(unit), UInt32(document.selections[unit])) }
        if rt_publish_snapshot(kernel.mailbox.handle, rack) == 0 {
            var token: UInt64 = 0
            _ = rt_claim_snapshot(kernel.mailbox.handle, &token)
            if token != 0 { rt_release_snapshot(kernel.mailbox.handle, token) }
            _ = rt_publish_snapshot(kernel.mailbox.handle, rack)
        }
    }
}

/// Reject unsupported formats during negotiation, before a host allocates or renders.
private final class RackOutputBus: AUAudioUnitBus {
    override init(format: AVAudioFormat) throws {
        try super.init(format: format)
        supportedChannelCounts = [2]
    }
    override func setFormat(_ format: AVAudioFormat) throws {
        guard format.sampleRate.isFinite, (22050...192000).contains(format.sampleRate), format.channelCount == 2,
              !format.isInterleaved, format.commonFormat == .pcmFormatFloat32 else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(kAudioUnitErr_FormatNotSupported))
        }
        try super.setFormat(format)
    }
}
