import Foundation
import Combine
import RedbirdCore

/// Device-independent MIDI routing. Only MainActor produces engine commands.
@MainActor final class MIDIControllerRouter {
    private weak var engine: AudioEngine?
    private let store: SettingsStore
    private let bindings: [UInt32: RackParameterBinding]
    private var subscription: AnyCancellable?
    private var profile: SettingsProfile
    private struct HeldNote {
        var channel: Int; var note: UInt8; var velocity: UInt8; var pressed: Bool
    }
    private var notes: [HeldNote] = []
    private var sustainedChannels: Set<Int> = []
    private(set) var learningAddress: UInt32?
    private var learningMode: MIDIEncoderMode = .absolute
    var currentNote: UInt8? { notes.last?.note }
    var onReset: (() -> Void)?
    var onChange: (() -> Void)?
    var onLearned: ((UInt32, Int, UInt8) -> Void)?
    init(engine: AudioEngine, store: SettingsStore) {
        self.engine = engine; self.store = store; profile = store.profile
        bindings = Dictionary(uniqueKeysWithValues: (engine.parameterBindings() + engine.synthParameterBindings() + engine.customPCFParameterBindings() + engine.mixerParameterBindings()).map { ($0.id.controlAddress!, $0) })
        engine.onLiveReset = { [weak self] in self?.clearHeldNotes() }
        subscription = store.$profile.filter(\.isValid).sink { [weak self] next in
            guard let self else { return }
            if next.midi.enabled != self.profile.midi.enabled || next.midi.sourceID != self.profile.midi.sourceID || next.midi.noteTarget != self.profile.midi.noteTarget || next.midiChannel != self.profile.midiChannel ||
                next.midi.patternTriggerTarget != self.profile.midi.patternTriggerTarget ||
                next.midi.patternTriggerChannel != self.profile.midi.patternTriggerChannel ||
                next.midi.patternTriggerBaseNote != self.profile.midi.patternTriggerBaseNote {
                self.cancelLearn(); self.panic()
            }
            if next.midi.controlsFollowTarget != self.profile.midi.controlsFollowTarget { self.cancelLearn() }
            self.profile = next
        }
    }
    func beginLearn(address: UInt32, mode: MIDIEncoderMode) {
        guard let binding = bindings[address], binding.id.isContinuousControl else { return }
        learningAddress = address; learningMode = mode; onChange?()
    }
    func cancelLearn() { learningAddress = nil; onChange?() }
    func panic() {
        clearHeldNotes()
        engine?.controller.livePanic(); onChange?()
    }
    private func clearHeldNotes() {
        engine?.midiRecording.finishAll()
        notes.removeAll(keepingCapacity: true); sustainedChannels.removeAll(keepingCapacity: true)
        onReset?()
    }
    /// Called once per receive batch, retaining MainActor as the sole producer.
    func flushImmediate() { engine?.controller.flushPending() }
    /// Lane zero is internal only: physical MIDI remains channels1...16. This
    /// separates held notes and recording ownership without inventing a device.
    func receiveComputerNote(_ note: UInt8, pressed: Bool) {
        receive(pressed ? .noteOn(channel:0,note:note,velocity:100) : .noteOff(channel:0,note:note), computer:true)
        flushImmediate()
    }
    func releaseComputerNotes() {
        let previous=notes.last, owned=notes.filter { $0.channel == 0 }
        notes.removeAll { $0.channel == 0 }
        if isPolyphonicTarget {
            for pitch in Set(owned.map(\.note)) where !notes.contains(where: { $0.note == pitch }) {
                engine?.controller.liveNoteOff(unit:profile.midi.noteTarget,note:Int(pitch))
            }
        } else { updateVoice(previous:previous) }
        flushImmediate()
        for note in owned { engine?.midiRecording.noteOff(channel:0,note:note.note) }
    }
    func receive(_ message: MIDIMessage) { receive(message,computer:false) }
    private func receive(_ message: MIDIMessage, computer: Bool) {
        guard computer ? message.channel == 0 : (profile.midi.enabled && (1...16).contains(message.channel)) else { return }
        let mainChannel = computer || profile.midiChannel == 0 || profile.midiChannel == message.channel
        let triggerChannel = profile.midi.patternTriggerChannel == 0 ? mainChannel :
            profile.midi.patternTriggerChannel == message.channel
        if !computer && profile.midi.patternTriggerTarget != .off && triggerChannel {
            switch message {
            case let .noteOn(_, note, velocity):
                guard note < 128, velocity > 0, velocity < 128 else { return }
                let offset = Int(note) - Int(profile.midi.patternTriggerBaseNote)
                if (0..<12).contains(offset) { triggerPattern(offset: offset); return }
            case let .noteOff(_, note):
                // Releasing a trigger pad must not release a keyboard voice.
                let offset = Int(note) - Int(profile.midi.patternTriggerBaseNote)
                if (0..<12).contains(offset) { return }
            case .controlChange: break
            }
        }
        // The dedicated pad channel bypasses the main filter only for trigger notes.
        guard mainChannel else { return }
        switch message {
        case let .controlChange(channel, cc, value):
            if cc == 120 || cc == 123 || cc == 121 { panic(); return }
            if cc == 64 {
                if value >= 64 { sustainedChannels.insert(channel) }
                else {
                    sustainedChannels.remove(channel)
                    let previous = notes.last
                    let released = notes.filter { $0.channel == channel && !$0.pressed }
                    notes.removeAll { $0.channel == channel && !$0.pressed }
                    if isPolyphonicTarget {
                        for note in Set(released.map(\.note)) where !notes.contains(where: { $0.note == note }) {
                            engine?.controller.liveNoteOff(unit: profile.midi.noteTarget, note: Int(note))
                        }
                    } else { updateVoice(previous: previous) }
                }
                return
            }
            guard cc < 120 else { return }
            if let address = learningAddress {
                var mappings = store.profile.midi.mappings
                // One physical CC controls one target; learning replaces its previous assignment.
                let bank = MIDIConfiguration.parameterUnit(address)
                mappings.removeAll { mapping in
                    let sameCC = (mapping.channel == channel || mapping.channel == 0) && mapping.controller == cc
                    let conflicts = !profile.midi.controlsFollowTarget || mapping.instrument == bank || mapping.instrument == nil || bank == nil
                    return mapping.parameterAddress == address || (sameCC && conflicts)
                }
                mappings.append(.init(channel: channel, controller: cc, parameterAddress: address, mode: learningMode))
                store.profile.midi.mappings = mappings
                onLearned?(address, channel, cc)
                cancelLearn(); return
            }
            for mapping in profile.midi.mappings where mapping.controller == cc && (mapping.channel == 0 || mapping.channel == channel) {
                if profile.midi.controlsFollowTarget, let bank = mapping.instrument, bank != profile.midi.noteTarget { continue }
                guard let binding = bindings[mapping.parameterAddress] else { continue }
                let low: Float = binding.id == .tempo ? 20 : 0
                let high: Float = binding.id == .tempo ? 240 : 1
                let current = (binding.read() - low) / (high - low)
                let value = low + mapping.mode.normalizedValue(raw: value, current: current) * (high - low)
                if let valid = binding.id.validated(value) { binding.write(valid) }
            }
        case let .noteOn(channel, note, velocity):
            guard note < 128, velocity > 0, velocity < 128 else { return }
            let unit = profile.midi.noteTarget
            if unit >= 2 {
                let instrument = computer ? ((1...11).contains(note) ? Int(note) : nil) : profile.midi.drumInstrument(note:note,unit:unit)
                if let instrument {
                    if computer {
                        engine?.controller.liveNoteOn(unit:unit,note:instrument,velocity:Float(velocity)/127)
                        flushImmediate()
                    }
                    engine?.midiRecording.noteOn(unit: unit, channel: channel, note: note, velocity: velocity, instrument: instrument)
                    if !computer { engine?.controller.liveNoteOn(unit:unit,note:instrument,velocity:Float(velocity)/127) }
                }
            } else {
                if computer {
                    engine?.controller.liveNoteOn(unit:unit,note:Int(note),velocity:Float(velocity)/127)
                    flushImmediate()
                }
                engine?.midiRecording.noteOn(unit: unit, channel: channel, note: note, velocity: velocity)
                notes.removeAll { $0.channel == channel && $0.note == note }
                notes.append(.init(channel: channel, note: note, velocity: velocity, pressed: true))
                if !computer { engine?.controller.liveNoteOn(unit:unit,note:Int(note),velocity:Float(velocity)/127) }
            }
        case let .noteOff(channel, note):
            if !computer { engine?.midiRecording.noteOff(channel:channel,note:note) }
            let previous = notes.last
            let wasHeld = notes.contains { $0.channel == channel && $0.note == note }
            if sustainedChannels.contains(channel) {
                for i in notes.indices where notes[i].channel == channel && notes[i].note == note { notes[i].pressed = false }
            } else { notes.removeAll { $0.channel == channel && $0.note == note } }
            if isPolyphonicTarget {
                if wasHeld && !notes.contains(where: { $0.note == note }) {
                    engine?.controller.liveNoteOff(unit: profile.midi.noteTarget, note: Int(note))
                }
            } else { updateVoice(previous: previous) }
            if computer { flushImmediate();engine?.midiRecording.noteOff(channel:channel,note:note) }
        }
    }
    private var isPolyphonicTarget: Bool {
        guard let engine, profile.midi.noteTarget < 2 else { return false }
        let unit = profile.midi.noteTarget
        if engine.clock.isPlaying, let telemetry = engine.synthScopeSource.telemetry, telemetry.isPlaying {
            return (unit == 0 ? telemetry.synthEngineOne : telemetry.synthEngineTwo) != .tb303
        }
        return (unit == 0 ? engine.synth1State : engine.synth2State).editingEngineKind != .tb303
    }
    private func triggerPattern(offset: Int) {
        guard let engine else { return }
        let units = profile.midi.patternTriggerTarget == .allUnits ? Array(0..<4) : [profile.midi.noteTarget]
        engine.controller.withPatternLaunchBatch {
            for unit in units {
                let selection = offset < 8 ? offset : offset - 8
                switch unit {
                case 0:
                    if offset < 8 { engine.synth1State.selectedPatternInBank = selection }
                    else { engine.synth1State.selectedBank = selection }
                case 1:
                    if offset < 8 { engine.synth2State.selectedPatternInBank = selection }
                    else { engine.synth2State.selectedBank = selection }
                case 2:
                    if offset < 8 { engine.tr808State.selectedPatternInBank = selection }
                    else { engine.tr808State.selectedBank = selection }
                case 3:
                    if offset < 8 { engine.tr909State.selectedPatternInBank = selection }
                    else { engine.tr909State.selectedBank = selection }
                default: break
                }
            }
        }
    }
    private func updateVoice(previous: HeldNote?) {
        guard let previous, notes.last?.channel != previous.channel || notes.last?.note != previous.note else { return }
        engine?.controller.liveNoteOff(unit: profile.midi.noteTarget, note: Int(previous.note))
        if let last = notes.last { engine?.controller.liveNoteOn(unit: profile.midi.noteTarget, note: Int(last.note), velocity: Float(last.velocity) / 127) }
    }
}
