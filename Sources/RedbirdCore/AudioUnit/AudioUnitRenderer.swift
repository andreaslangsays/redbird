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
    var maximumFrames = 512
    var sampleRate = 44100.0
    var expectedSampleTime: Double?
    var hostPlaying = false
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
        rt_callback_close(kernel.mailbox.handle)
    }
    deinit {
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
    }
    func resetNotes() {
        held.update(repeating: 0, count: 256); sustained.update(repeating: 0, count: 256); pedal = 0; monoNoteOne = -1; monoNoteTwo = -1
        for u in 0..<4 { command(kind: 8, unit: UInt32(u)) }
    }
    func command(kind: UInt32, unit: UInt32 = 0, note: Int = 0, value: Float = 0) {
        kernel.applyHostEvent(.init(kind: kind, unit: unit, value: value, integer: UInt64(note), generation: kernel.mailbox.transportGeneration))
    }
    func storeParameter(_ id: ParameterID, value: Float, dirty: Bool) {
        if value >= 0.5 {
            switch id {
            case .s1PcfOn, .s2PcfOn, .d8PcfOn, .d9PcfOn:
                for candidate in 0..<4 {
                    let other: ParameterID = candidate == 0 ? .s1PcfOn : candidate == 1 ? .s2PcfOn : candidate == 2 ? .d8PcfOn : .d9PcfOn
                    if other != id { rt_au_store(controls, other.rawValue, 0, dirty) }
                }
            case .s1CompOn, .s2CompOn, .d8CompOn, .d9CompOn, .fxMasterCompOn:
                for candidate in 0..<5 {
                    let other: ParameterID = candidate == 0 ? .s1CompOn : candidate == 1 ? .s2CompOn : candidate == 2 ? .d8CompOn : candidate == 3 ? .d9CompOn : .fxMasterCompOn
                    if other != id { rt_au_store(controls, other.rawValue, 0, dirty) }
                }
            default: break
            }
        }
        rt_au_store(controls, id.rawValue, value, dirty)
    }
    func parameter(address: UInt64, value: Float) {
        guard address < 0x8000, let id = ParameterID(rawValue: UInt32(bitPattern: addresses[Int(address)])), let v = id.auValidated(value) else { return }
        storeParameter(id, value: v, dirty: false)
        kernel.applyHostEvent(.init(kind: 1, parameter: id.rawValue, value: v))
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
            let newRoute = rt_au_route_load(controls)
            if newRoute != route { resetNotes(); route = newRoute }
            for i in 0..<parameterCount {
                var value: Float = 0
                if rt_au_take(controls, UInt32(i), &value) { kernel.applyHostEvent(.init(kind: 1, parameter: UInt32(i), value: value)) }
            }
            if let musicalContext {
                var tempo: Double = 0
                if musicalContext(&tempo, nil, nil, nil, nil, nil), tempo.isFinite {
                    kernel.applyHostEvent(.init(kind: 1, parameter: ParameterID.tempo.rawValue, value: Float(tempo)))
                }
            }
            if let transport {
                var state = AUHostTransportStateFlags()
                if transport(&state, nil, nil, nil) {
                    let moving = state.contains(.moving)
                    let discontinuity = expectedSampleTime.map { abs(time.pointee.mSampleTime - $0) > 0.5 } ?? false
                    if moving != hostPlaying || discontinuity {
                        resetNotes()
                        if moving { command(kind: 2) }
                        else { _ = kernel.mailbox.requestStop() }
                    }
                    hostPlaying = moving
                }
            }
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
