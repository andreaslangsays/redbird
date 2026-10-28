import Foundation
import RealtimeSupport
import RedbirdNativeEngine
import RedbirdReferenceDSP

private struct CxxSynthCursor {
    var free = false, initialized = false
    var nextBeat: Double = 0, startBeat: Double = 0, duration: Double = 4, stepBeats: Double = 0.25
    var patternID: UInt32 = 0
    var revision: UInt64 = 0
}

private struct CxxPendingFlam {
    var remaining: Int = 0
    var instrument: UInt8 = 0
    var velocity: Float = 0
}

/// Event-aware host for the reconstructed C++ DSP. Contiguous spans cross the C ABI
/// once; notes, gates, previews and flams are applied before their exact output sample.
/// Original assets/data are distinguished from modern DSP approximations in the handover.
final class CxxDirectAdapter {
    private let engine: OpaquePointer
    var latencyFrames: Int { Int(redbird_engine_latency_frames(engine)) }
    private let sampleRate: Double
    private var synthClock = SynthPatternClock()
    private let synthScheduler = SynthPatternScheduler()
    private let synthCursors: UnsafeMutablePointer<CxxSynthCursor>
    private let liveTokens: UnsafeMutablePointer<UInt64>
    private var synthRouting = PatternSynthRouting()
    let patternPlayback = PatternPlayback()
    private var counter: Double = 0
    private var step = 0
    private var firstTick = false
    private let recordingLimitSeconds: Double
    private var recordingArmed = false
    private var recordingFrames: UInt64 = 0
    private(set) var recordingLimitReached = false
    var recordingSeconds: Double { Double(recordingFrames) / sampleRate }
    func setRecordingArmed(_ armed: Bool) { recordingArmed = armed }
    func resetRecordingTimeline() { recordingFrames = 0; recordingLimitReached = false }
    private var free303One: UInt32 = 0, free303Two: UInt32 = 0
    private var gate1 = 0
    private var gate2 = 0
    private var live1 = -1, live2 = -1
    private var preview1 = 0
    private var preview2 = 0
    private var previewToken1: UInt64 = 0
    private var previewToken2: UInt64 = 0
    private var flam: UnsafeMutablePointer<CxxPendingFlam>
    private let leftBusPointers: UnsafeMutablePointer<UnsafeMutablePointer<Float>?>
    private let rightBusPointers: UnsafeMutablePointer<UnsafeMutablePointer<Float>?>
    internal private(set) var renderCallCount: UInt64 = 0
    private(set) var lastStep = 0
    private(set) var hasTriggered = false
    private(set) var previousWasPlaying = false
    private(set) var lastTickOffset: Int?
    
    init(sampleRate: Double, maxFrames: Int, samples: PreparedSampleLibrary, recordingLimitSeconds: Double = 900) throws {
        self.sampleRate = sampleRate
        self.recordingLimitSeconds = recordingLimitSeconds.isFinite && recordingLimitSeconds > 0 ? recordingLimitSeconds : 900
        synthCursors = .allocate(capacity: 2); synthCursors.initialize(repeating: CxxSynthCursor(), count: 2)
        liveTokens = .allocate(capacity: 256); liveTokens.initialize(repeating: 0, count: 256)
        guard let native = redbird_engine_create(sampleRate, Int32(maxFrames)) else {
            throw RenderPreparationError.engineInitializationFailed
        }
        self.engine = native
        self.flam = .allocate(capacity: 12)
        self.flam.initialize(repeating: CxxPendingFlam(), count: 12)
        self.leftBusPointers = .allocate(capacity: 13)
        self.leftBusPointers.initialize(repeating: nil, count: 13)
        self.rightBusPointers = .allocate(capacity: 13)
        self.rightBusPointers.initialize(repeating: nil, count: 13)
        
        // Load all 46 authentic AIFF drum samples into native engine
        for id in 1000...1045 {
            if let s = samples.getSample(id: id) {
                redbird_engine_load_sample(native, Int32(id), s.ptr, Int32(s.count), s.sourceSampleRate)
            }
        }

        // Initialize default parameter values
        for param in DSPParameter.allCases {
            redbird_engine_set_parameter(native, UInt32(param.rawValue), param.defaultValue)
        }
    }
    
    deinit {
        synthCursors.deinitialize(count: 2); synthCursors.deallocate()
        liveTokens.deinitialize(count: 256); liveTokens.deallocate()
        flam.deinitialize(count: 12)
        flam.deallocate()
        leftBusPointers.deinitialize(count: 13); leftBusPointers.deallocate()
        rightBusPointers.deinitialize(count: 13); rightBusPointers.deallocate()
        redbird_engine_destroy(engine)
    }
    
    func setPCFSteps(rack: UnsafePointer<RTRackSnapshot>) {
        redbird_engine_set_pcf_steps(engine, rt_pcf_values(rack), Int32(rt_pcf_length(rack)))
    }
    var pcfPhase: Double { redbird_engine_pcf_phase(engine) }
    private(set) var pcfMask: UInt64 = 0
    private(set) var compMask: UInt64 = 0
    
    var channelMixerEnabled: Bool { redbird_engine_get_parameter(engine,0x7400)>0.5 }
    func configureMixer(_ command: RTCommand) {
        if command.value>0.5 {
            withUnsafeBytes(of:command.mixer) { bytes in
                let values=bytes.bindMemory(to:Float.self)
                for unit in 0..<4 { for effect in 0..<3 {
                    let value=values[unit*3+effect]
                    if value.isFinite { redbird_engine_set_parameter(engine,UInt32(0x7410+unit*16+effect),max(0,min(1,value))) }
                } }
            }
        }
        redbird_engine_set_parameter(engine,0x7400,command.value>0.5 ? 1:0)
    }
    func setParameter(_ id: ParameterID, value: Float) {
        if let address = id.globalSoundAddress { redbird_engine_set_parameter(engine, address, value); return }
        if id == .s1Engine || id == .s2Engine {
            guard value.isFinite else { return }
            let unit = id == .s1Engine ? 0 : 1
            let kind = SynthEngineKind(rawValue: Int(max(0, min(5, value.rounded()))))!
            if synthRouting.setTrackEngine(unit: unit, kind: kind) { applySynthEngine(unit: unit) }
            return
        }
        if let address = id.synthAddress { redbird_engine_set_parameter(engine, address, value); return }
        if id.rawValue >= ParameterID.trim303One.rawValue && id.rawValue <= ParameterID.trim909.rawValue {
            redbird_engine_set_parameter(engine, 0x7000 + id.rawValue - ParameterID.trim303One.rawValue, value)
            return
        }
        if id.rawValue >= ParameterID.trimEngine303.rawValue && id.rawValue <= ParameterID.trimEngineWavetable.rawValue {
            redbird_engine_set_parameter(engine, 0x7010 + id.rawValue - ParameterID.trimEngine303.rawValue, value)
            return
        }
        guard let param = id.nativeParameter else { return }
        redbird_engine_set_parameter(engine, UInt32(param.rawValue), value)
        switch id {
        case .s1PcfOn: if value > 0.5 { pcfMask |= 1 } else { pcfMask &= ~1 }
        case .s2PcfOn: if value > 0.5 { pcfMask |= 2 } else { pcfMask &= ~2 }
        case .d8PcfOn: if value > 0.5 { pcfMask |= 4 } else { pcfMask &= ~4 }
        case .d9PcfOn: if value > 0.5 { pcfMask |= 8 } else { pcfMask &= ~8 }
        
        case .s1CompOn: if value > 0.5 { compMask = (channelMixerEnabled ? compMask : (compMask & ~0x1F)) | 1 } else { compMask &= ~1 }
        case .s2CompOn: if value > 0.5 { compMask = (channelMixerEnabled ? compMask : (compMask & ~0x1F)) | 2 } else { compMask &= ~2 }
        case .d8CompOn: if value > 0.5 { compMask = (channelMixerEnabled ? compMask : (compMask & ~0x1F)) | 4 } else { compMask &= ~4 }
        case .d9CompOn: if value > 0.5 { compMask = (channelMixerEnabled ? compMask : (compMask & ~0x1F)) | 8 } else { compMask &= ~8 }
        case .fxMasterCompOn: if value > 0.5 { compMask = (channelMixerEnabled ? compMask : (compMask & ~0x1F)) | 16 } else { compMask &= ~16 }
        default: break
        }
    }

    /// HOST access. Native scope controls/handoff are atomic; engine remains
    /// owned by this adapter throughout the synchronous call.
    func setScopeEnabled(unit: Int, enabled: Bool) {
        guard (0..<2).contains(unit) else { return }
        redbird_engine_set_scope_enabled(engine, Int32(unit), enabled)
    }

    func copyScope(unit: Int, into destination: UnsafeMutablePointer<RedbirdScopeFrame>) -> Bool {
        guard (0..<2).contains(unit) else {
            destination.pointee.generation = 0
            destination.pointee.bucketCount = 0
            destination.pointee.durationSeconds = 0
            return false
        }
        return redbird_engine_copy_scope(engine, Int32(unit), destination)
    }

    func activeEngine(unit: Int) -> SynthEngineKind {
        synthRouting.effectiveEngine(unit: unit)
    }

    /// Called by the render owner after snapshot adoption and before auditions/MIDI.
    func syncStoppedSynthEngines(rack: UnsafePointer<RTRackSnapshot>) {
        for unit: UInt32 in 0..<2 {
            let pattern = rt_pattern(rack, unit, rt_selected(rack, unit))!
            latchSynthEngine(unit: Int(unit), pattern: pattern)
        }
    }

    private func latchSynthEngine(unit: Int, pattern: UnsafePointer<RTPattern>) {
        let kind = SynthEngineKind(rawValue: Int(rt_pattern_engine(pattern)))
        if synthRouting.latchPattern(unit: unit, override: kind) { applySynthEngine(unit: unit) }
    }

    private func applySynthEngine(unit: Int) {
        synthScheduler.clearTokens(unit: unit)
        for i in unit*128..<(unit+1)*128 { liveTokens[i] = 0 }
        // Release incompatible ownership before changing mode. The native setter
        // retains its short output transition, but cannot transfer a held gate.
        if unit == 0, previewToken1 != 0 { redbird_engine_note_off_synth(engine, 0, previewToken1); previewToken1 = 0 }
        if unit == 1, previewToken2 != 0 { redbird_engine_note_off_synth(engine, 1, previewToken2); previewToken2 = 0 }
        redbird_engine_note_off_bass(engine, Int32(unit), 0)
        if unit == 0 { gate1 = 0; preview1 = 0; live1 = -1 }
        else { gate2 = 0; preview2 = 0; live2 = -1 }
        redbird_engine_set_parameter(engine, unit == 0 ? 0x7100 : 0x7200,
                                     Float(synthRouting.effectiveEngine(unit: unit).rawValue))
    }
    
    func stop() {
        redbird_engine_reset(engine)
        patternPlayback.reset()
        synthClock.reset(); synthScheduler.reset()
        for u in 0..<2 { synthCursors[u] = CxxSynthCursor() }
        liveTokens.update(repeating: 0, count: 256)
        counter = 0
        firstTick = false
        hasTriggered = false
        previousWasPlaying = false
        lastTickOffset = nil
        step = 0
        lastStep = 0
        gate1 = 0
        gate2 = 0
        preview1 = 0
        preview2 = 0
        previewToken1 = 0
        previewToken2 = 0
        free303One = 0
        free303Two = 0
        live1 = -1; live2 = -1
        for i in 0..<12 { flam[i] = CxxPendingFlam() }
    }
    
    func start() {
        stop()
        firstTick = true
    }
    
    func rewind() {
        resetRecordingTimeline()
        stop()
    }
    
    func preview(unit: UInt8, note: UInt8, accent: Bool) {
        if unit == 0 ? live1 >= 0 : live2 >= 0 { return }
        if unit == 0, previewToken1 != 0 {
            redbird_engine_note_off_synth(engine, 0, previewToken1)
            previewToken1 = 0
        } else if unit == 1, previewToken2 != 0 {
            redbird_engine_note_off_synth(engine, 1, previewToken2)
            previewToken2 = 0
        }
        if activeEngine(unit: Int(unit)) != .tb303 {
            let token = redbird_engine_note_on_synth(engine, Int32(unit), note, 1.0, accent, 0)
            if unit == 0 { previewToken1 = token } else { previewToken2 = token }
        } else {
            redbird_engine_trigger_bass(engine, Int32(unit), note, 1.0, accent, false)
        }
        if unit == 0 {
            preview1 = Int(sampleRate * 0.22)
        } else {
            preview2 = Int(sampleRate * 0.22)
        }
    }
    
    private func triggerBass(unit: UInt8, pattern: UnsafePointer<RTPattern>, patternStep: Int, samplesPerStep: Double) {
        if unit == 0 ? live1 >= 0 : live2 >= 0 { return }
        let s = rt_step(pattern, UInt32(patternStep))
        if s.flags & 4 == 0 {
            let accent = (s.flags & 1) != 0
            let slide = (s.flags & 2) != 0
            redbird_engine_trigger_bass(engine, Int32(unit), UInt8(s.note), 1.0, accent, slide)
            synthScheduler.bindToken(unit: Int(unit), noteID: UInt32(patternStep + 1), token: redbird_engine_legacy_synth_token(engine, Int32(unit)))
            let length = slide ? Int(ceil(samplesPerStep)) + 1 : Int(samplesPerStep * (s.reserved == 0 ? 0.6 : Double(s.reserved)/127))
            if unit == 0 { gate1 = length } else { gate2 = length }
        } else {
            if (s.flags & 2) != 0 {
                redbird_engine_pause_slide_bass(engine, Int32(unit), UInt8(s.note))
            } else {
                redbird_engine_note_off_bass(engine, Int32(unit), 0)
            }
            if unit == 0 { gate1 = 0 } else { gate2 = 0 }
        }
    }
    
    func liveNoteOn(unit: Int, note: Int, velocity: Float) {
        guard (0..<4).contains(unit), (0...127).contains(note) else { return }
        if unit < 2 {
            if activeEngine(unit: unit) != .tb303 {
                let index = unit*128 + note
                redbird_engine_note_off_synth(engine, Int32(unit), liveTokens[index])
                liveTokens[index] = redbird_engine_note_on_synth(engine, Int32(unit), UInt8(note), velocity, velocity >= 0.8, 0)
                return
            }
            if unit == 0 { live1 = note; gate1 = 0; preview1 = 0 }
            else { live2 = note; gate2 = 0; preview2 = 0 }
            redbird_engine_trigger_bass(engine, Int32(unit), UInt8(note), velocity, velocity >= 0.8, false)
        } else if (1...11).contains(note) {
            redbird_engine_trigger_drum(engine, Int32(unit), Int32(note), velocity, -1, -1, -1, false, -1)
        }
    }
    func liveNoteOff(unit: Int, note: Int) {
        guard (0..<2).contains(unit), (0...127).contains(note) else { return }
        if activeEngine(unit: unit) != .tb303 {
            let index = unit*128 + note
            redbird_engine_note_off_synth(engine, Int32(unit), liveTokens[index]); liveTokens[index] = 0
            return
        }
        if unit == 0, live1 == note { redbird_engine_note_off_bass(engine, 0, UInt8(note)); live1 = -1 }
        else if unit == 1, live2 == note { redbird_engine_note_off_bass(engine, 1, UInt8(note)); live2 = -1 }
    }
    func livePanic(unit: Int) {
        guard (0..<4).contains(unit) else { return }
        redbird_engine_all_notes_off_unit(engine, Int32(unit))
        if unit < 2 {
            liveTokens.advanced(by: unit*128).update(repeating: 0, count: 128)
            synthScheduler.clearTokens(unit: unit)
            if unit == 0 { live1 = -1; gate1 = 0; preview1 = 0; previewToken1 = 0; free303One = 0 }
            else { live2 = -1; gate2 = 0; preview2 = 0; previewToken2 = 0; free303Two = 0 }
        } else if unit == 3 { for i in 0..<12 { flam[i] = CxxPendingFlam() } }
    }
    func livePanic() {
        redbird_engine_all_notes_off(engine)
        liveTokens.update(repeating: 0, count: 256)
        for unit in 0..<2 { synthScheduler.clearTokens(unit: unit) }
        live1 = -1; live2 = -1; gate1 = 0; gate2 = 0; preview1 = 0; preview2 = 0
        previewToken1 = 0; previewToken2 = 0; free303One = 0; free303Two = 0
        for i in 0..<12 { flam[i] = CxxPendingFlam() }
    }
    private func triggerDrums(unit: UInt8, pattern: UnsafePointer<RTPattern>, patternStep: Int) {
        let index = UInt32(patternStep)
        let total = rt_hit(pattern, 0, index) > 0
        let accentLevel = redbird_engine_get_parameter(engine, unit == 2 ? 0x3005 : 0x4000)
        let ch = rt_hit(pattern, unit == 2 ? 11 : 8, index)
        let oh = rt_hit(pattern, unit == 2 ? 10 : 9, index)
        
        for inst in 1...11 {
            let value = rt_hit(pattern, UInt32(inst), index)
            guard value > 0 else { continue }
            if oh > 0 && ch > 0 && inst == (unit == 2 ? 11 : 8) { continue }
            let velocity = redbird_control_drum_step_gain(Int32(unit), Int32(value), total, accentLevel, false)
            redbird_engine_trigger_drum(engine, Int32(unit), Int32(inst), velocity, -1.0, -1.0, -1.0, false, -1.0)
            
            if unit == 3 && value == 3 {
                let flamTime = redbird_engine_get_parameter(engine, 0x4001)
                for i in 0..<12 where flam[i].remaining == 0 {
                    flam[i] = CxxPendingFlam(
                        remaining: Int(sampleRate * (0.01 + Double(flamTime) * 0.05)),
                        instrument: UInt8(inst),
                        velocity: redbird_control_drum_step_gain(Int32(unit), Int32(value), total, accentLevel, true)
                    )
                    break
                }
            }
            if unit == 2 && inst == 10 && ch > 0 {
                redbird_engine_choke_hi_hats(engine, 2)
            }
        }
    }
    
    func activeSynthLoopDuration(unit: Int) -> Double { synthCursors[unit].duration }
    func activeSynthLoopStart(unit: Int) -> Double { synthCursors[unit].startBeat }
    func activeSynthBeat(unit: Int) -> Double {
        guard synthCursors[unit].initialized else { return 0 }
        return max(0, min(synthCursors[unit].duration, synthClock.musicalBeat(shuffle: currentShuffle) - synthCursors[unit].startBeat))
    }
    private var currentShuffle: Float = 0
    private func nextSynthBeat(unit: Int) -> Double? {
        synthCursors[unit].free ? synthScheduler.nextEventBeat(unit: unit) : nil
    }
    private func startSynthStep(unit: Int, beat: Double, rack: UnsafePointer<RTRackSnapshot>, bpm: Double, shuffle: Float, legacyInterval: Double? = nil) {
        let cursor = patternPlayback.beginStep(rack: rack, unit: UInt32(unit))
        if cursor.step == 0 {
            let previousEngine = activeEngine(unit: unit)
            latchSynthEngine(unit: unit, pattern: cursor.pattern)
            let sameLoop = synthCursors[unit].initialized && synthCursors[unit].patternID == cursor.id && previousEngine == activeEngine(unit: unit)
            if !sameLoop { synthScheduler.clearTokens(unit: unit) }
            let payload = rt_synth_pattern(rack, UInt32(unit), cursor.id)!
            // A retained modern payload must not suppress the 303 step sequencer.
            let isFree = (activeEngine(unit: unit) != .tb303 || cursor.pattern.pointee.freeMode != 0) && payload.pointee.hasFreeNotes != 0
            if isFree && !synthCursors[unit].free { redbird_engine_note_off_bass(engine, Int32(unit), 0) }
            synthCursors[unit].free = isFree
            synthCursors[unit].initialized = true
            synthCursors[unit].patternID = cursor.id
            synthCursors[unit].revision = cursor.pattern.pointee.revision
            synthCursors[unit].startBeat = beat
            // Legacy triplet timing deliberately remains unchanged. Only explicit free patterns use it.
            let stepBeats = isFree && cursor.pattern.pointee.triplet != 0 ? 1.0/6.0 : 0.25
            synthCursors[unit].stepBeats = stepBeats
            synthCursors[unit].duration = cursor.pattern.pointee.durationBeats > 0 ? cursor.pattern.pointee.durationBeats : Double(cursor.pattern.pointee.length) * stepBeats
            if isFree {
                if unit == 0 { gate1 = 0 } else { gate2 = 0 }
                synthScheduler.beginPattern(unit: unit, pattern: payload, startBeat: beat, durationBeats: synthCursors[unit].duration)
                return
            }
        }
        let upcoming = (SynthPatternClock.warped(beat + 0.25, shuffle: shuffle) - SynthPatternClock.warped(beat, shuffle: shuffle)) * 60 * sampleRate / bpm
        triggerBass(unit: UInt8(unit), pattern: cursor.pattern, patternStep: cursor.step, samplesPerStep: legacyInterval ?? upcoming)
        synthCursors[unit].nextBeat = beat + 0.25
    }
    private func processSynthEvents(unit: Int, rack: UnsafePointer<RTRackSnapshot>, bpm: Double, shuffle: Float) {
        // At most 128 offs + 128 ons + loop boundary and next-loop zero-time ons.
        // Minimum duration is 1/6 beat, far larger than one sample at supported tempos.
        for _ in 0..<514 {
            guard let beat = nextSynthBeat(unit: unit), synthClock.samplesUntil(beat: beat, bpm: bpm, sampleRate: sampleRate, shuffle: shuffle) == 0 else { break }
            if !synthCursors[unit].free {
                startSynthStep(unit: unit, beat: beat, rack: rack, bpm: bpm, shuffle: shuffle)
                continue
            }
            guard let event = synthScheduler.popNextEvent(unit: unit) else { break }
            switch event.kind {
            case .noteOff:
                let boundToken = synthScheduler.takeToken(unit: unit, noteID: event.noteID)
                if activeEngine(unit: unit) == .tb303 {
                    if (unit == 0 ? free303One : free303Two) == event.noteID {
                        redbird_engine_note_off_bass(engine, Int32(unit), 0)
                        if unit == 0 { free303One = 0 } else { free303Two = 0 }
                    }
                    continue
                }
                redbird_engine_note_off_synth(engine, Int32(unit), boundToken ?? 0)
            case .loopEnd:
                patternPlayback.beginLoop(unit: UInt32(unit))
                startSynthStep(unit: unit, beat: event.beat, rack: rack, bpm: bpm, shuffle: shuffle)
            case .noteOn:
                if activeEngine(unit: unit) == .tb303 {
                    if unit == 0 ? live1 < 0 : live2 < 0 {
                        redbird_engine_trigger_bass(engine, Int32(unit), event.note, event.velocity, event.accent, event.legatoFromID != nil)
                        if unit == 0 { free303One = event.noteID } else { free303Two = event.noteID }
                        synthScheduler.bindToken(unit: unit, noteID: event.noteID, token: UInt64(event.noteID))
                    }
                    continue
                }
                let from = event.legatoFromID.map { id in
                    event.legatoFromPreviousLoop ? synthScheduler.previousToken(unit: unit, noteID: id) : synthScheduler.token(unit: unit, noteID: id)
                } ?? nil
                let token = redbird_engine_note_on_synth(engine, Int32(unit), event.note, event.velocity, event.accent, from ?? 0)
                synthScheduler.bindToken(unit: unit, noteID: event.noteID, token: token)
            }
        }
    }

    private func refreshFreePatterns(rack: UnsafePointer<RTRackSnapshot>) {
        for unit in 0..<2 where synthCursors[unit].initialized {
            let p = rt_pattern(rack, UInt32(unit), synthCursors[unit].patternID)!
            guard p.pointee.revision != synthCursors[unit].revision else { continue }
            let payload = rt_synth_pattern(rack, UInt32(unit), synthCursors[unit].patternID)!
            let isFree = (activeEngine(unit: unit) != .tb303 || p.pointee.freeMode != 0) && payload.pointee.hasFreeNotes != 0
            if !synthCursors[unit].free {
                synthCursors[unit].revision = p.pointee.revision
                guard isFree else { continue }
                redbird_engine_note_off_bass(engine, Int32(unit), 0)
                if unit == 0 { gate1 = 0; free303One = 0 } else { gate2 = 0; free303Two = 0 }
                synthCursors[unit].free = true
                synthCursors[unit].stepBeats = p.pointee.triplet != 0 ? 1.0/6.0 : 0.25
            }
            let now = synthClock.musicalBeat(shuffle: currentShuffle)
            let duration = p.pointee.durationBeats > 0 ? p.pointee.durationBeats : Double(p.pointee.length) * synthCursors[unit].stepBeats
            var elapsed = max(0, now - synthCursors[unit].startBeat)
            if elapsed >= duration { synthCursors[unit].startBeat = now; elapsed = 0 }
            synthCursors[unit].duration = duration; synthCursors[unit].revision = p.pointee.revision
            synthScheduler.replacePattern(unit: unit, pattern: payload, startBeat: synthCursors[unit].startBeat, durationBeats: duration, elapsed: elapsed) { token in
                redbird_engine_note_off_synth(engine, Int32(unit), token)
                if activeEngine(unit: unit) == .tb303 {
                    if (unit == 0 ? UInt64(free303One) : UInt64(free303Two)) == token {
                        redbird_engine_note_off_bass(engine, Int32(unit), 0)
                        if unit == 0 { free303One = 0 } else { free303Two = 0 }
                    }
                }
            }
            if payload.pointee.hasFreeNotes == 0 || (activeEngine(unit: unit) == .tb303 && (p.pointee.freeMode == 0 || payload.pointee.noteCount == 0)) {
                redbird_engine_note_off_bass(engine, Int32(unit), 0)
                if unit == 0 { free303One = 0 } else { free303Two = 0 }
                if p.pointee.freeMode == 0 {
                    synthCursors[unit].free = false; patternPlayback.beginLoop(unit: UInt32(unit))
                }
            }
        }
    }

    @inline(__always) private func renderSpanMultiBus(count: Int, offset: Int, leftBusses: [UnsafeMutablePointer<Float>], rightBusses: [UnsafeMutablePointer<Float>], activeSubBusMask: UInt32) {
        renderCallCount &+= 1
        for b in 0..<13 {
            if b < leftBusses.count && b < rightBusses.count {
                leftBusPointers[b] = leftBusses[b].advanced(by: offset)
                rightBusPointers[b] = rightBusses[b].advanced(by: offset)
            } else {
                leftBusPointers[b] = nil
                rightBusPointers[b] = nil
            }
        }
        redbird_engine_render_multibus(engine, Int32(count), leftBusPointers, rightBusPointers, activeSubBusMask)
    }

    func renderMultiBus(frameCount: Int, leftBusses: [UnsafeMutablePointer<Float>], rightBusses: [UnsafeMutablePointer<Float>], baseOffset: Int = 0, activeSubBusMask: UInt32, rack: UnsafePointer<RTRackSnapshot>, playing: Bool, bpm: Double, shuffle: Float) -> (Float, Float) {
        lastTickOffset = nil
        currentShuffle = shuffle
        let base = sampleRate * 60.0 / (bpm * 4.0)
        var peakL: Float = 0
        var peakR: Float = 0
        var spanStart = 0
        
        let limitFrames = UInt64((recordingLimitSeconds * sampleRate).rounded())
        if playing { refreshFreePatterns(rack: rack) }
        for frame in 0..<frameCount {
            let reachedNow = (recordingArmed || recordingFrames > 0) && playing && recordingFrames >= limitFrames && !recordingLimitReached
            if reachedNow { recordingLimitReached = true; recordingFrames = limitFrames }
            let running = playing && (!recordingArmed || !recordingLimitReached)
            if running && (recordingArmed || recordingFrames > 0) && recordingFrames < limitFrames { recordingFrames &+= 1 }
            let duration = base * (step % 2 == 0 ? 1.0 - Double(shuffle) * 0.33 : 1.0 + Double(shuffle) * 0.33)
            let tickDue = running && (firstTick || counter + 1 >= duration)
            var synthDue = false
            if running {
                for unit in 0..<2 {
                    if let beat = nextSynthBeat(unit: unit), synthClock.samplesUntil(beat: beat, bpm: bpm, sampleRate: sampleRate, shuffle: shuffle) == 0 { synthDue = true }
                }
            }
            var eventDue = reachedNow || synthDue || tickDue || (preview1 == 1 || preview2 == 1) ||
                (running && !tickDue && (gate1 == 1 || gate2 == 1))
            if !eventDue {
                for i in 0..<12 where flam[i].remaining == 1 { eventDue = true; break }
            }
            if eventDue && frame > spanStart {
                renderSpanMultiBus(count: frame - spanStart, offset: baseOffset + spanStart, leftBusses: leftBusses, rightBusses: rightBusses, activeSubBusMask: activeSubBusMask)
                spanStart = frame
            }
            if reachedNow { redbird_engine_all_notes_off(engine) }
            if running && synthDue {
                for unit in 0..<2 { processSynthEvents(unit: unit, rack: rack, bpm: bpm, shuffle: shuffle) }
            }
            if preview1 > 0 {
                preview1 -= 1
                if preview1 == 0 {
                    if previewToken1 != 0 {
                        redbird_engine_note_off_synth(engine, 0, previewToken1)
                        previewToken1 = 0
                    } else if !running || (synthCursors[0].free ? free303One == 0 : gate1 == 0) {
                        redbird_engine_note_off_bass(engine, 0, 0)
                    }
                }
            }
            if preview2 > 0 {
                preview2 -= 1
                if preview2 == 0 {
                    if previewToken2 != 0 {
                        redbird_engine_note_off_synth(engine, 1, previewToken2)
                        previewToken2 = 0
                    } else if !running || (synthCursors[1].free ? free303Two == 0 : gate2 == 0) {
                        redbird_engine_note_off_bass(engine, 1, 0)
                    }
                }
            }
            for i in 0..<12 where flam[i].remaining > 0 {
                flam[i].remaining -= 1
                if flam[i].remaining == 0 {
                    redbird_engine_trigger_drum(engine, 3, Int32(flam[i].instrument), flam[i].velocity, -1.0, -1.0, -1.0, false, -1.0)
                }
            }
            
            if running {
                counter += 1
                if firstTick || counter >= duration {
                    if firstTick {
                        firstTick = false
                        counter = 0
                    } else {
                        counter -= duration
                    }
                    lastTickOffset = frame
                    previousWasPlaying = hasTriggered
                    hasTriggered = true
                    let upcoming = base * ((step + 1) % 2 == 0 ? 1.0 - Double(shuffle) * 0.33 : 1.0 + Double(shuffle) * 0.33)
                    for unit in 0..<2 where !synthCursors[unit].free {
                        if !synthDue || synthCursors[unit].nextBeat <= synthClock.musicalBeat(shuffle: shuffle) + 0.000001 {
                            startSynthStep(unit: unit, beat: synthClock.musicalBeat(shuffle: shuffle), rack: rack, bpm: bpm, shuffle: shuffle, legacyInterval: upcoming)
                            processSynthEvents(unit: unit, rack: rack, bpm: bpm, shuffle: shuffle)
                        }
                    }
                    let d8 = patternPlayback.beginStep(rack: rack, unit: 2)
                    let d9 = patternPlayback.beginStep(rack: rack, unit: 3)
                    triggerDrums(unit: 2, pattern: d8.pattern, patternStep: d8.step)
                    triggerDrums(unit: 3, pattern: d9.pattern, patternStep: d9.step)
                    lastStep = step
                    step = (step + 1) % 16
                } else {
                    if gate1 > 0 {
                        gate1 -= 1
                        if gate1 == 0 { redbird_engine_note_off_bass(engine, 0, 0) }
                    }
                    if gate2 > 0 {
                        gate2 -= 1
                        if gate2 == 0 { redbird_engine_note_off_bass(engine, 1, 0) }
                    }
                }
            }
            if running { synthClock.advance(samples: 1, bpm: bpm, sampleRate: sampleRate) }
        }
        for unit in 0..<2 where synthCursors[unit].free {
            patternPlayback.freePosition(unit: UInt32(unit), beat: activeSynthBeat(unit: unit), stepBeats: synthCursors[unit].stepBeats)
        }
        if frameCount > spanStart {
            renderSpanMultiBus(count: frameCount - spanStart, offset: baseOffset + spanStart, leftBusses: leftBusses, rightBusses: rightBusses, activeSubBusMask: activeSubBusMask)
        }
        if (recordingArmed || recordingFrames > 0) && playing && recordingFrames >= limitFrames && !recordingLimitReached {
            recordingLimitReached = true; recordingFrames = limitFrames; redbird_engine_all_notes_off(engine)
        }
        if !leftBusses.isEmpty && !rightBusses.isEmpty {
            let l = leftBusses[0]
            let r = rightBusses[0]
            for frame in 0..<frameCount {
                peakL = max(peakL, abs(l[baseOffset + frame]))
                peakR = max(peakR, abs(r[baseOffset + frame]))
            }
        }
        return (peakL, peakR)
    }

    func render(frameCount: Int, left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, rack: UnsafePointer<RTRackSnapshot>, playing: Bool, bpm: Double, shuffle: Float) -> (Float, Float) {
        return renderMultiBus(frameCount: frameCount, leftBusses: [left], rightBusses: [right], baseOffset: 0, activeSubBusMask: 0, rack: rack, playing: playing, bpm: bpm, shuffle: shuffle)
    }
}
