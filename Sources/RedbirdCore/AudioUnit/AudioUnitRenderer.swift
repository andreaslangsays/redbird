import AVFoundation
import AudioToolbox
import RealtimeSupport

/// Prepared once; owned by the render block as well as its AU. No UI references.
final class AudioUnitRenderer {
    static let busCount = 13
    let parameterCount = ParameterID.allCases.count
    let kernel = RenderKernel(backend: .cxxDirect)
    let controls = rt_au_controls_create()!
    let left = UnsafeMutablePointer<Float>.allocate(capacity: 4096)
    let right = UnsafeMutablePointer<Float>.allocate(capacity: 4096)
    let busLeft: [UnsafeMutablePointer<Float>]
    let busRight: [UnsafeMutablePointer<Float>]
    var lastRenderedSampleTime: Double = .nan
    var activeSubBusMask: UInt32 = 0
    let addresses = UnsafeMutablePointer<Int32>.allocate(capacity: 0x8000)
    let held = UnsafeMutablePointer<UInt16>.allocate(capacity: 256)
    let sustained = UnsafeMutablePointer<UInt16>.allocate(capacity: 256)
    let noteOrder = UnsafeMutablePointer<UInt64>.allocate(capacity: 256)
    let velocities = UnsafeMutablePointer<Float>.allocate(capacity: 256)
    var noteSequence: UInt64 = 0
    var monoNoteOne = -1, monoNoteTwo = -1
    var pedal: UInt16 = 0
    var route: UInt32 = 0
    private var soloMask: UInt32 = 0
    private var mixerRevision: UInt64 = 0
    private var renderedMixer = RenderCommand(kind: 12)
    var maximumFrames = 512
    var sampleRate = 44100.0
    var expectedSampleTime: Double?
    var hostPlaying = false
    private var previousHostBeat: Double?
    private var expectedHostBeat: Double?
    private var previousSongMode = false
    var transport: AUHostTransportStateBlock?
    var musicalContext: AUHostMusicalContextBlock?
    init() {
        left.initialize(repeating: 0, count: 4096); right.initialize(repeating: 0, count: 4096)
        busLeft = (0..<AudioUnitRenderer.busCount).map { _ in
            let p = UnsafeMutablePointer<Float>.allocate(capacity: 4096)
            p.initialize(repeating: 0, count: 4096)
            return p
        }
        busRight = (0..<AudioUnitRenderer.busCount).map { _ in
            let p = UnsafeMutablePointer<Float>.allocate(capacity: 4096)
            p.initialize(repeating: 0, count: 4096)
            return p
        }
        addresses.initialize(repeating: -1, count: 0x8000)
        noteOrder.initialize(repeating: 0, count: 256); velocities.initialize(repeating: 0, count: 256)
        held.initialize(repeating: 0, count: 256); sustained.initialize(repeating: 0, count: 256)
        for id in ParameterID.allCases {
            addresses[Int(id.audioUnitAddress)] = Int32(id.rawValue)
            rt_au_store(controls, id.rawValue, id.auDefault, true)
        }
        _ = ParameterID.mixerMixIDs.count
        _ = ParameterID.compressorRouteIDs.count
        rt_callback_close(kernel.mailbox.handle)
        kernel.automationFeedbackControls=controls
    }
    deinit {
        kernel.automationFeedbackControls=nil
        rt_au_controls_destroy(controls)
        left.deallocate(); right.deallocate()
        for p in busLeft { p.deallocate() }
        for p in busRight { p.deallocate() }
        addresses.deallocate(); held.deallocate(); sustained.deallocate(); noteOrder.deallocate(); velocities.deallocate()
    }
    func close() {
        rt_callback_close(kernel.mailbox.handle)
        while rt_callback_count(kernel.mailbox.handle) != 0 { Thread.sleep(forTimeInterval: 0.0001) }
        // Cache state belongs to audio until every callback has left.
        lastRenderedSampleTime = .nan
        previousHostBeat = nil; expectedHostBeat = nil; previousSongMode = false
    }
    func resetNotes() {
        held.update(repeating: 0, count: 256); sustained.update(repeating: 0, count: 256); pedal = 0; monoNoteOne = -1; monoNoteTwo = -1
        for u in 0..<4 { command(kind: 8, unit: UInt32(u)) }
    }
    func command(kind: UInt32, unit: UInt32 = 0, note: Int = 0, value: Float = 0) {
        kernel.applyHostEvent(.init(kind: kind, unit: unit, value: value, integer: UInt64(note), generation: kernel.mailbox.transportGeneration))
    }
    private func legacyMixValue(_ index: Int) -> Float {
        let id: ParameterID
        switch index {
        case 0: id = .s1DistOn; case 1: id = .s1PcfOn; case 2: id = .s1CompOn
        case 3: id = .s2DistOn; case 4: id = .s2PcfOn; case 5: id = .s2CompOn
        case 6: id = .d8DistOn; case 7: id = .d8PcfOn; case 8: id = .d8CompOn
        case 9: id = .d9DistOn; case 10: id = .d9PcfOn; default: id = .d9CompOn
        }
        return rt_au_load(controls, id.rawValue) >= 0.5 ? 1 : 0
    }
    func controlValue(_ id: ParameterID) -> Float {
        if let location = id.mixerLocation {
            let index = location.unit * 3 + location.effect.rawValue
            let pending = rt_au_mixer_pending(controls)
            if pending & (1 << 16) != 0 && pending & (1 << index) == 0 { return legacyMixValue(index) }
            var derived: Float = 0
            if rt_au_mixer_derived(controls, UInt32(index), &derived) { return derived }
        }
        return rt_au_load(controls, id.rawValue)
    }
    private func normalizeLegacyCompressors(dirty: Bool) {
        var found = false
        for id in ParameterID.compressorRouteIDs {
            if rt_au_load(controls, id.rawValue) >= 0.5 {
                if found { rt_au_store(controls, id.rawValue, 0, dirty) }
                else { found = true }
            }
        }
    }
    /// Non-render only; the AU serializes complete publications with its host lock.
    func publishMixer(_ configuration: MixerConfiguration?) {
        let command = RenderCommand.mixerConfiguration(configuration)
        _ = rt_au_mixer_take_automation(controls)
        for id in ParameterID.mixerMixIDs { rt_au_store(controls, id.rawValue, configuration?.parameterValue(id) ?? 1, false) }
        rt_au_store(controls, ParameterID.mixerEnabled.rawValue, configuration == nil ? 0 : 1, false)
        if configuration == nil { normalizeLegacyCompressors(dirty: true) }
        withUnsafeBytes(of: command.storage.mixer) { bytes in
            rt_au_mixer_publish(controls, bytes.bindMemory(to: Float.self).baseAddress!, configuration == nil ? 0 : 1)
        }
    }
    func resetMixerReader() { mixerRevision = 0; renderedMixer = RenderCommand(kind: 12) }
    func storeParameter(_ id: ParameterID, value: Float, dirty: Bool) {
        if let location = id.mixerLocation {
            let upgrade = rt_au_load(controls, ParameterID.mixerEnabled.rawValue) < 0.5
            rt_au_store(controls, id.rawValue, value, true)
            rt_au_store(controls, ParameterID.mixerEnabled.rawValue, 1, false)
            rt_au_mixer_automate(controls, UInt32(location.unit * 3 + location.effect.rawValue), upgrade)
            return
        }
        if id == .mixerEnabled {
            let upgrade = value >= 0.5 && rt_au_load(controls, id.rawValue) < 0.5
            rt_au_store(controls, id.rawValue, value, false)
            if value < 0.5 { normalizeLegacyCompressors(dirty: true) }
            rt_au_mixer_automate(controls, 12, upgrade)
            return
        }
        if value >= 0.5 && id.isExclusiveRoute && rt_au_load(controls, ParameterID.mixerEnabled.rawValue) < 0.5 {
            for other in ParameterID.compressorRouteIDs where other != id { rt_au_store(controls, other.rawValue, 0, dirty) }
        }
        rt_au_store(controls, id.rawValue, value, dirty)
    }
    private func applyMixerCommand(_ command: RenderCommand) {
        kernel.applyHostEvent(command)
        if command.storage.value < 0.5 {
            // Mode automation also restores the chosen legacy route at this exact event offset.
            for id in ParameterID.compressorRouteIDs {
                kernel.applyHostEvent(.init(kind: 1, parameter: id.rawValue, value: rt_au_load(controls, id.rawValue)))
            }
        }
        renderedMixer = command
    }
    /// Render owner only. One coherent batch is accepted before any dependent route parameter.
    private func applyMixerChanges() {
        var command = RenderCommand(kind: 12)
        var enabled: UInt32 = 0
        let accepted = withUnsafeMutableBytes(of: &command.storage.mixer) { bytes in
            rt_au_mixer_take(controls, bytes.bindMemory(to: Float.self).baseAddress!, &enabled, &mixerRevision)
        }
        if accepted {
            command.storage.value = enabled == 0 ? 0 : 1
            applyMixerCommand(command)
        }
        let pending = rt_au_mixer_take_automation(controls)
        guard pending != 0 else { return }
        command = renderedMixer
        // Native Song automation may have changed these targets since the last AU event.
        command.storage.value=rt_au_load(controls,ParameterID.mixerEnabled.rawValue)
        withUnsafeMutableBytes(of:&command.storage.mixer) { bytes in
            let values=bytes.bindMemory(to:Float.self)
            for index in 0..<12 { values[index]=controlValue(ParameterID.mixerMixIDs[index]) }
        }
        let requestedMode = rt_au_load(controls, ParameterID.mixerEnabled.rawValue)
        let upgrading = pending & (1 << 16) != 0 || (command.storage.value < 0.5 && (pending & 0x0fff != 0 || (pending & (1 << 12) != 0 && requestedMode >= 0.5)))
        if pending & (1 << 12) != 0 { command.storage.value = requestedMode }
        else if pending & 0x0fff != 0 { command.storage.value = 1 }
        withUnsafeMutableBytes(of: &command.storage.mixer) { bytes in
            let values = bytes.bindMemory(to: Float.self)
            for index in 0..<12 {
                let id = ParameterID.mixerMixIDs[index]
                if pending & (1 << index) != 0 {
                    var value: Float = 0
                    _ = rt_au_take(controls, id.rawValue, &value)
                    values[index] = value
                } else if upgrading {
                    values[index] = legacyMixValue(index)
                    _ = rt_au_mixer_derive(controls, UInt32(index), values[index], mixerRevision)
                }
            }
        }
        applyMixerCommand(command)
    }
    func parameter(address: UInt64, value: Float) {
        guard address < 0x8000, let id = ParameterID(rawValue: UInt32(bitPattern: addresses[Int(address)])), let v = id.auValidated(value) else { return }
        applyMixerChanges()
        storeParameter(id, value: v, dirty: false)
        if id.mixerLocation != nil || id == .mixerEnabled { applyMixerChanges() }
        else { kernel.applyHostEvent(.init(kind: 1, parameter: id.rawValue, value: v)) }
    }
    func release(_ pitch: Int, unit: Int) {
        command(kind: 7, unit: UInt32(unit), note: pitch)
        guard unit < 2, kernel.hostSynthEngine(unit: unit) == .tb303, (unit == 0 ? monoNoteOne : monoNoteTwo) == pitch else { return }
        var latest = -1, order: UInt64 = 0
        for i in 0..<128 where held[unit*128+i] != 0 || sustained[unit*128+i] != 0 {
            if noteOrder[unit*128+i] >= order { latest = i; order = noteOrder[unit*128+i] }
        }
        if unit == 0 { monoNoteOne = latest } else { monoNoteTwo = latest }
        if latest >= 0 { command(kind: 6, unit: UInt32(unit), note: latest, value: velocities[unit*128+latest]) }
    }
    func midi(status: UInt8, note: UInt8, value: UInt8) {
        guard note < 128, value < 128 else { return }
        let channel = Int(status & 15) + 1
        let filter = Int((route >> 8) & 31)
        guard filter == 0 || filter == channel else { return }
        let mask = UInt16(1) << (channel - 1)
        // Multitimbral routing:
        // Channels 1..4 map directly to units 0..3 (Synth 1, Synth 2, TR-808, TR-909)
        // when Omni/multitimbral mode (filter == 0) is active.
        // Otherwise, or for channels > 4, route to the selected UI target (route & 3).
        let unit: Int
        if filter == 0 && (1...4).contains(channel) {
            unit = channel - 1
        } else {
            unit = Int(route & 3)
        }
        let pitch = Int(note), index = min(unit, 1)*128 + Int(note)
        switch status & 0xf0 {
        case 0x90 where value > 0:
            if unit < 2 {
                held[index] |= mask; sustained[index] &= ~mask
                noteSequence &+= 1; noteOrder[index] = noteSequence; velocities[index] = Float(value)/127
                if unit == 0 { monoNoteOne = pitch } else { monoNoteTwo = pitch }
                command(kind: 6, unit: UInt32(unit), note: pitch, value: Float(value)/127)
            } else {
                // Default pad layout, matching the standalone app (36...46).
                let inst = pitch - 36 + 1
                if (1...11).contains(inst) { command(kind: 6, unit: UInt32(unit), note: inst, value: Float(value)/127) }
            }
        case 0x80, 0x90:
            guard unit < 2 else { return }
            held[index] &= ~mask
            if pedal & mask != 0 { sustained[index] |= mask }
            else if held[index] == 0 && sustained[index] == 0 { release(pitch, unit: unit) }
        case 0xb0:
            if note == 120 || note == 123 {
                pedal &= ~mask
                if unit < 2 {
                    var anyRemaining = false
                    for i in 0..<128 {
                        let index = unit*128+i
                        let wasHeld = (held[index] | sustained[index]) & mask != 0
                        held[index] &= ~mask; sustained[index] &= ~mask
                        if wasHeld && held[index] == 0 && sustained[index] == 0 { release(i, unit: unit) }
                        if held[index] != 0 || sustained[index] != 0 { anyRemaining = true }
                    }
                    if !anyRemaining {
                        command(kind: 9, unit: UInt32(unit))
                        if unit == 0 { monoNoteOne = -1 } else { monoNoteTwo = -1 }
                    }
                } else { command(kind: 9, unit: UInt32(unit)) }
            }
            else if note == 64 && unit < 2 {
                if value >= 64 { pedal |= mask }
                else {
                    pedal &= ~mask
                    for i in 0..<128 where sustained[unit*128+i] & mask != 0 {
                        sustained[unit*128+i] &= ~mask
                        if held[unit*128+i] == 0 && sustained[unit*128+i] == 0 { release(i, unit: unit) }
                    }
                }
            } else {
                let id: ParameterID?
                switch note {
                case 7: id = unit == 0 ? .s1Volume : unit == 1 ? .s2Volume : unit == 2 ? .d8Volume : .d9Volume
                case 10: id = unit == 0 ? .s1Pan : unit == 1 ? .s2Pan : unit == 2 ? .d8Pan : .d9Pan
                case 74 where unit < 2: id = unit == 0 ? .s1Cutoff : .s2Cutoff
                case 71 where unit < 2: id = unit == 0 ? .s1Resonance : .s2Resonance
                default: id = nil
                }
                if let id { parameter(address: id.audioUnitAddress, value: Float(value)/127) }
            }
        default: break
        }
    }
    func render(flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>, time: UnsafePointer<AudioTimeStamp>, frames: UInt32, bus: Int, output: UnsafeMutablePointer<AudioBufferList>, events: UnsafePointer<AURenderEvent>?) -> OSStatus {
        let buffers = UnsafeMutableAudioBufferListPointer(output)
        func clear() { for b in buffers { if let p = b.mData { memset(p, 0, Int(b.mDataByteSize)) } } }
        guard rt_callback_enter(kernel.mailbox.handle) else { clear(); return kAudioUnitErr_Uninitialized }
        defer { rt_callback_leave(kernel.mailbox.handle) }
        guard (0..<AudioUnitRenderer.busCount).contains(bus), frames <= maximumFrames, frames <= 4096, buffers.count == 2 else { clear(); return kAudioUnitErr_TooManyFramesToProcess }
        for i in 0..<2 {
            guard buffers[i].mNumberChannels == 1 else { clear(); return kAudioUnitErr_FormatNotSupported }
            if buffers[i].mData == nil {
                buffers[i].mData = UnsafeMutableRawPointer(i == 0 ? busLeft[bus] : busRight[bus])
                buffers[i].mDataByteSize = frames * 4
            }
            guard buffers[i].mDataByteSize >= frames * 4 else { clear(); return kAudioUnitErr_TooManyFramesToProcess }
        }
        let count = Int(frames)
        let isNewSampleTime = (time.pointee.mSampleTime != lastRenderedSampleTime) || lastRenderedSampleTime.isNaN
        if isNewSampleTime {
            lastRenderedSampleTime = time.pointee.mSampleTime
            let monitorMask = rt_au_solo_load(controls)
            if monitorMask != soloMask {
                kernel.applyHostEvent(.init(kind: 11, integer: UInt64(monitorMask)))
                soloMask = monitorMask
            }
            let newRoute = rt_au_route_load(controls)
            if newRoute != route { resetNotes(); route = newRoute }
            applyMixerChanges()
            for i in 0..<parameterCount {
                if let id = ParameterID(rawValue: UInt32(i)), id == .mixerEnabled || id.mixerLocation != nil { continue }
                var value: Float = 0
                if rt_au_take(controls, UInt32(i), &value) { kernel.applyHostEvent(.init(kind: 1, parameter: UInt32(i), value: value)) }
            }
            var hostBeat: Double?
            var hostTempo = 120.0
            if let musicalContext {
                var tempo: Double = 0, beat: Double = .nan
                if musicalContext(&tempo, nil, nil, &beat, nil, nil) {
                    if tempo.isFinite, tempo > 0 {
                        hostTempo = tempo
                        kernel.applyHostEvent(.init(kind: 1, parameter: ParameterID.tempo.rawValue, value: Float(tempo)))
                    }
                    if beat.isFinite, beat >= 0 { hostBeat = beat }
                }
            }
            // Adopt a pending coherent rack even if this callback has no dirty
            // scalar controls, before deciding whether host beat seeks apply.
            kernel.applyHostEvent(.init(kind: 0))
            let songMode = kernel.songModeEnabled
            let sampleDiscontinuity = expectedSampleTime.map { abs(time.pointee.mSampleTime - $0) > 0.5 } ?? false
            // Some hosts return a stale beat until their next transport update.
            // An unchanged beat must not seek the song back on every callback.
            let beatDiscontinuity: Bool
            if let beat = hostBeat, let previous = previousHostBeat, let expected = expectedHostBeat {
                beatDiscontinuity = abs(beat - previous) > 1e-9 && abs(beat - expected) > 2 * hostTempo / (60 * sampleRate)
            } else { beatDiscontinuity = false }
            var started = false
            if let transport {
                var state = AUHostTransportStateFlags()
                if transport(&state, nil, nil, nil) {
                    let moving = state.contains(.moving)
                    // A nonloop song may have stopped itself while the host
                    // remains moving. Host loops/seeks must start it again
                    // before applying the new musical position.
                    if moving != hostPlaying || sampleDiscontinuity || (songMode && beatDiscontinuity) {
                        resetNotes()
                        if moving { command(kind: 2); started = true }
                        else { _ = kernel.mailbox.requestStop() }
                    }
                    hostPlaying = moving
                }
            }
            if songMode, let beat = hostBeat,
               started || sampleDiscontinuity || beatDiscontinuity || !previousSongMode {
                kernel.applyHostEvent(.init(kind: 13, integer: beat.bitPattern, generation: kernel.mailbox.transportGeneration))
            }
            previousSongMode = songMode
            previousHostBeat = hostBeat
            expectedHostBeat = hostBeat.map { $0 + (hostPlaying ? Double(frames) * hostTempo / (60 * sampleRate) : 0) }
            expectedSampleTime = time.pointee.mSampleTime + Double(frames)
            var offset = 0, event = events, budget = 4096
            while let e = event, budget > 0 {
                budget -= 1
                let delta = e.pointee.head.eventSampleTime == AUEventSampleTimeImmediate ? 0 : Double(e.pointee.head.eventSampleTime) - time.pointee.mSampleTime
                if delta >= Double(count), count > 0 { break }
                let target = max(offset, min(count, delta.isFinite ? Int(max(0, min(Double(count), delta))) : 0))
                if target > offset {
                    kernel.renderMultiBus(frameCount: target - offset, leftBusses: busLeft, rightBusses: busRight, baseOffset: offset, activeSubBusMask: activeSubBusMask)
                    offset = target
                }
                switch e.pointee.head.eventType {
                case .parameter, .parameterRamp: parameter(address: e.pointee.parameter.parameterAddress, value: e.pointee.parameter.value)
                case .MIDI:
                    if e.pointee.MIDI.length >= 3 && e.pointee.MIDI.cable == 0 { let d = e.pointee.MIDI.data; midi(status: d.0, note: d.1, value: d.2) }
                default: break
                }
                event = e.pointee.head.next.map { UnsafePointer($0) }
            }
            if offset < count {
                kernel.renderMultiBus(frameCount: count - offset, leftBusses: busLeft, rightBusses: busRight, baseOffset: offset, activeSubBusMask: activeSubBusMask)
            }
        }
        
        let l = buffers[0].mData!.assumingMemoryBound(to: Float.self)
        let r = buffers[1].mData!.assumingMemoryBound(to: Float.self)
        if l != busLeft[bus] { memcpy(l, busLeft[bus], count * 4) }
        if r != busRight[bus] { memcpy(r, busRight[bus], count * 4) }
        flags.pointee.remove(.unitRenderAction_OutputIsSilence)
        return noErr
    }
}
