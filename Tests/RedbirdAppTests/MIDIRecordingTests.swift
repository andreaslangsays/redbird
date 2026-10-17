import XCTest
import RedbirdCore
import RealtimeSupport
@testable import Redbird

@MainActor struct MIDIRecordingRig {
    let engine: AudioEngine
    let store: SettingsStore
    let router: MIDIControllerRouter
    let suite: String
    init() {
        suite = "MIDIRecording.\(UUID().uuidString)"
        store = SettingsStore(defaults: UserDefaults(suiteName: suite)!)
        engine = AudioEngine(startDevice: false, startPolling: false)
        router = MIDIControllerRouter(engine: engine, store: store)
        engine.clock.bpm = 120
        for state in [engine.synth1State, engine.synth2State] {
            state.engineKind = .mini3
            var empty = TB303Pattern.empty(); empty.freeNotes = []
            state.currentPattern = empty
            state.patterns[1] = empty
        }
    }
    func start(record: Bool = true) { engine.isRecording = record; engine.startPlayback() }
    func render(_ count: Int) {
        var left = [Float](repeating: 0, count: count), right = left
        engine.renderOffline(frameCount: count, left: &left, right: &right)
    }
    func on(_ note: UInt8 = 60, velocity: UInt8 = 110, channel: Int = 1) {
        router.receive(.noteOn(channel: channel, note: note, velocity: velocity))
    }
    func off(_ note: UInt8 = 60, channel: Int = 1) { router.receive(.noteOff(channel: channel, note: note)) }
    func cleanup() { engine.shutdown(); UserDefaults().removePersistentDomain(forName: suite) }
}

@MainActor final class MIDIRecordingTests: XCTestCase {
    func testStoppedOrUnarmedTransportDoesNotWriteNotes() {
        let rig = MIDIRecordingRig(); defer { rig.cleanup() }
        rig.engine.isRecording = true
        rig.on(); rig.off()
        XCTAssertEqual(rig.engine.synth1State.currentPattern.freeNotes, [])
        rig.start(record: false); rig.render(4410); rig.on(); rig.render(2205); rig.off()
        XCTAssertEqual(rig.engine.synth1State.currentPattern.freeNotes, [])
    }
    func testFreeChordKeepsIndependentDurationsVelocityAndSnap() throws {
        let rig = MIDIRecordingRig(); defer { rig.cleanup() }
        rig.engine.synth1State.snap = .sixteenth
        rig.start(); rig.render(4410) // .2 beat; quantized onset .25
        rig.on(60, velocity: 90); rig.on(64, velocity: 110); rig.on(67, velocity: 80)
        rig.render(11025); rig.off(64); rig.off(60) // .5-beat keys
        rig.render(2205); rig.off(67) // .6 beat
        let notes = try XCTUnwrap(rig.engine.synth1State.currentPattern.freeNotes)
        XCTAssertEqual(notes.count, 3)
        for (pitch, duration, velocity, accent) in [(UInt8(60), 0.5, Float(90)/127, false), (64, 0.5, Float(110)/127, true), (67, 0.6, Float(80)/127, false)] {
            let note = try XCTUnwrap(notes.first { $0.midiNote == pitch })
            XCTAssertEqual(note.startBeat, 0.25, accuracy: 0.0001)
            XCTAssertEqual(note.durationBeats, duration, accuracy: 0.0001)
            XCTAssertEqual(note.velocity, velocity, accuracy: 0.0001)
            XCTAssertEqual(note.isAccent, accent)
        }
        XCTAssertNoThrow(try FreeSynthPatternEditing.validate(rig.engine.synth1State.currentPattern))
    }
    func testHeldNoteClipsAtFirstLoopEndEvenWhenMultipleLoopsPassWithoutUIPoll() throws {
        let rig = MIDIRecordingRig(); defer { rig.cleanup() }
        rig.engine.synth1State.currentPattern.stepCount = 4 // 1 beat
        rig.start(); rig.render(17640); rig.on() // .8
        rig.render(46305) // 2.9 beats; current beat .9, later than onset .8
        rig.engine.pollTelemetry()
        let note = try XCTUnwrap(rig.engine.synth1State.currentPattern.freeNotes?.first)
        XCTAssertEqual(note.startBeat, 0.8, accuracy: 0.0001)
        XCTAssertEqual(note.durationBeats, 0.2, accuracy: 0.0001)
        rig.render(2205); rig.off()
        XCTAssertEqual(rig.engine.synth1State.currentPattern.freeNotes?.count, 1)
    }
    func testStopRecOffAndPanicFinalizeHeldNotesWithoutDuplicates() throws {
        for action in 0..<4 {
            let rig = MIDIRecordingRig(); defer { rig.cleanup() }
            rig.start(); rig.render(4410); rig.on(); rig.render(6615)
            if action == 0 { rig.engine.stopPlayback() }
            if action == 1 { rig.engine.isRecording = false }
            if action == 2 { rig.router.panic() }
            if action == 3 { rig.engine.rewind() }
            let note = try XCTUnwrap(rig.engine.synth1State.currentPattern.freeNotes?.first)
            XCTAssertEqual(note.durationBeats, 0.3, accuracy: 0.0001)
            rig.off()
            XCTAssertEqual(rig.engine.synth1State.currentPattern.freeNotes?.count, 1)
        }
    }
    func testRecordingRemainsInOriginalPatternAfterEditorSelectionChanges() throws {
        let rig = MIDIRecordingRig(); defer { rig.cleanup() }
        rig.start(); rig.render(4410); rig.on(); rig.render(4410)
        rig.engine.synth1State.selectedPatternInBank = 1
        rig.render(2205); rig.off()
        XCTAssertEqual(rig.engine.synth1State.patterns[0].freeNotes?.count, 1)
        XCTAssertEqual(rig.engine.synth1State.patterns[1].freeNotes, [])
        let note = try XCTUnwrap(rig.engine.synth1State.patterns[0].freeNotes?.first)
        XCTAssertEqual(note.durationBeats, 0.2, accuracy: 0.0001)
        rig.on(64); rig.render(2205); rig.off(64)
        XCTAssertEqual(rig.engine.synth1State.patterns[1].freeNotes, [], "Do not record at an old playhead position into a queued pattern")
    }
    func testSameBatchNoteOffCreatesShortNoteRatherThanWholeLoopAndTargetChangeFinalizes() throws {
        let rig = MIDIRecordingRig(); defer { rig.cleanup() }
        rig.start(); rig.render(4410); rig.on(); rig.off()
        let short = try XCTUnwrap(rig.engine.synth1State.currentPattern.freeNotes?.first)
        XCTAssertLessThan(short.durationBeats, 0.01)
        rig.on(64); rig.render(4410); _ = rig.store.selectMIDITarget(1)
        XCTAssertEqual(rig.engine.synth1State.currentPattern.freeNotes?.count, 2)
        rig.render(2205); rig.off(64)
        XCTAssertEqual(rig.engine.synth2State.currentPattern.freeNotes, [])
    }
    func testModernNoteOffAndSustainReleaseEveryChordVoice() {
        let rig = MIDIRecordingRig(); defer { rig.cleanup() }
        rig.start(record: false); rig.render(64)
        while rig.engine.controller.mailbox.pop() != nil {}
        rig.on(60); rig.on(64); rig.off(60)
        var kinds: [UInt32] = [], pitches: [UInt64] = []
        while let c = rig.engine.controller.mailbox.pop() { kinds.append(c.storage.kind); pitches.append(c.integer) }
        XCTAssertEqual(kinds, [6, 6, 7]); XCTAssertEqual(pitches, [60, 64, 60])
        rig.router.receive(.controlChange(channel: 1, controller: 64, value: 127))
        rig.on(67); rig.off(64); rig.off(67)
        while rig.engine.controller.mailbox.pop() != nil {}
        rig.router.receive(.controlChange(channel: 1, controller: 64, value: 0))
        var offs: [UInt64] = []
        while let c = rig.engine.controller.mailbox.pop() { if c.storage.kind == 7 { offs.append(c.integer) } }
        XCTAssertEqual(Set(offs), [64, 67])
    }
    func testPatternTriggerPadsAndFilteredChannelsDoNotCreateRecordedNotes() {
        let rig = MIDIRecordingRig(); defer { rig.cleanup() }
        rig.store.profile.midiChannel = 1
        rig.store.profile.midi.patternTriggerTarget = .activeUnit
        rig.start(); rig.render(4410)
        rig.on(37, channel: 10); rig.off(37, channel: 10)
        rig.on(64, channel: 2); rig.render(2205); rig.off(64, channel: 2)
        XCTAssertEqual(rig.engine.synth1State.selectedPatternInBank, 1)
        XCTAssertEqual(rig.engine.synth1State.patterns[0].freeNotes, [])
        XCTAssertEqual(rig.engine.synth1State.patterns[1].freeNotes, [])
    }
    func testSecondSynthRecordsFullMIDIRangeInsideTripletPattern() throws {
        let rig = MIDIRecordingRig(); defer { rig.cleanup() }
        _ = rig.store.selectMIDITarget(1)
        rig.engine.synth2State.currentPattern.stepCount = 1
        rig.engine.synth2State.currentPattern.isTriplet = true
        rig.start(); rig.render(1103); rig.on(0); rig.on(127)
        rig.render(1103); rig.off(0); rig.off(127)
        let notes = try XCTUnwrap(rig.engine.synth2State.currentPattern.freeNotes)
        XCTAssertEqual(notes.map(\.midiNote).sorted(), [0, 127])
        for note in notes {
            XCTAssertEqual(note.startBeat, 1103.0 / 22050, accuracy: 0.0001)
            XCTAssertEqual(note.durationBeats, 1103.0 / 22050, accuracy: 0.0001)
        }
        XCTAssertEqual(rig.engine.synth1State.currentPattern.freeNotes, [])
        XCTAssertNoThrow(try FreeSynthPatternEditing.validate(rig.engine.synth2State.currentPattern))
    }

    func testLegacyTripletRecordingProjectsPlayingCursorIntoFreeGrid() throws {
        let rig = MIDIRecordingRig(); defer { rig.cleanup() }
        rig.engine.synth1State.currentPattern.freeNotes = nil
        rig.engine.synth1State.currentPattern.isTriplet = true
        rig.engine.synth1State.currentPattern.stepCount = 6
        rig.start(); rig.render(26460); rig.on() // legacy beat 1.2 -> free beat .8
        rig.render(3308); rig.off()
        let note = try XCTUnwrap(rig.engine.synth1State.currentPattern.freeNotes?.first)
        XCTAssertEqual(note.startBeat, 0.8, accuracy: 0.0001)
        XCTAssertEqual(note.durationBeats, 0.1, accuracy: 0.0001)
    }

    func testRecorded303StepPlaysAfterModernPatternSwitch() {
        let rig = MIDIRecordingRig(); defer { rig.cleanup() }
        rig.engine.synth1State.engineKind = .tb303 // retains the modern pattern's free payload
        rig.engine.synth2State.volume = 0
        rig.engine.tr808State.volume = 0; rig.engine.tr909State.volume = 0
        rig.start(); rig.render(64); rig.on(48); rig.off(48)
        rig.engine.stopPlayback(); rig.engine.startPlayback()
        var left = [Float](repeating: 0, count: 4096), right = left
        rig.engine.renderOffline(frameCount: 4096, left: &left, right: &right)
        XCTAssertGreaterThan(left.map { abs($0) }.max() ?? 0, 0.0001)
    }

    func testSongFreeRecordingGrowsWithoutEditorAcrossOldLoopsAndRecOffKeepsLength() throws {
        let rig = MIDIRecordingRig(); defer { rig.cleanup() }
        rig.engine.synth1State.currentPattern.mode = .free
        rig.engine.synth1State.currentPattern.freeLengthBeats = 1
        rig.engine.synth1State.engineKind = .tb303
        rig.start(); rig.render(17640); rig.on(60) // .8 beat
        rig.render(110250) // 5 more beats without UI polls
        rig.engine.pollTelemetry()
        XCTAssertGreaterThanOrEqual(rig.engine.synth1State.currentPattern.durationBeats, 8)
        rig.off(60)
        let note = try XCTUnwrap(rig.engine.synth1State.currentPattern.freeNotes?.first)
        XCTAssertEqual(note.startBeat, 0.8, accuracy: 0.0001)
        XCTAssertEqual(note.durationBeats, 5, accuracy: 0.0001)
        rig.engine.isRecording = false
        XCTAssertEqual(rig.engine.synth1State.currentPattern.durationBeats, 8)
        XCTAssertEqual(rig.engine.synth1State.patterns[1].durationBeats, 4)
        XCTAssertNoThrow(try FreeSynthPatternEditing.validate(rig.engine.synth1State.currentPattern))
    }

    func testFreeRecordingBeyond128NotesDoesNotTruncateAndKeepsOtherSynthLength() throws {
        let rig = MIDIRecordingRig(); defer { rig.cleanup() }
        rig.engine.synth1State.currentPattern.mode = .free
        rig.engine.synth1State.currentPattern.freeLengthBeats = 1
        rig.engine.synth2State.currentPattern.stepCount = 7
        rig.start(); rig.render(64)
        for index in 0..<160 {
            rig.on(UInt8(60 + index % 12)); rig.render(128); rig.off(UInt8(60 + index % 12))
        }
        rig.engine.isRecording = false
        XCTAssertEqual(rig.engine.synth1State.currentPattern.freeNotes?.count, 160)
        XCTAssertEqual(rig.engine.synth2State.currentPattern.stepCount, 7)
    }

    func testFreeRecordingAudioLimitTelemetryFinalizesHeldNoteWithoutIntermediatePolling() throws {
        let rig = MIDIRecordingRig(); defer { rig.cleanup() }
        rig.engine.clock.bpm = 240
        rig.engine.synth1State.currentPattern.mode = .free
        rig.engine.synth1State.currentPattern.freeLengthBeats = 1
        rig.start(); rig.render(4410); rig.on(60)
        // Deterministically simulate the completed audio block at the 900-second limit.
        // The renderer's sample-exact timer is covered separately by its short-limit test.
        var telemetry = RTTelemetry()
        XCTAssertTrue(rt_read_telemetry(rig.engine.controller.mailbox.handle, &telemetry))
        telemetry.recordingSeconds = 900; telemetry.recordingLimitReached = 1
        telemetry.synthBeatOne = 3600; telemetry.synthLoopDurationOne = 3600
        telemetry.playing = 0; telemetry.hasTriggered = 1
        rt_write_telemetry(rig.engine.controller.mailbox.handle, &telemetry)
        rig.engine.pollTelemetry()
        XCTAssertFalse(rig.engine.clock.isPlaying)
        XCTAssertFalse(rig.engine.isRecording)
        let note = try XCTUnwrap(rig.engine.synth1State.currentPattern.freeNotes?.first)
        XCTAssertGreaterThan(note.durationBeats, 3598)
        XCTAssertEqual(note.startBeat + note.durationBeats, 3600, accuracy: 0.0001)
        XCTAssertNoThrow(try FreeSynthPatternEditing.validate(rig.engine.synth1State.currentPattern))
        XCTAssertNoThrow(try RackDocumentCodec.decodePattern(RackDocumentCodec.encode(rig.engine.patternDocument(unit: 0))))
    }

    func testSwitchingFromFreeClosesHeldNoteAndPreservesItBeyondNormalEndpoint() throws {
        let rig = MIDIRecordingRig(); defer { rig.cleanup() }
        rig.engine.synth1State.currentPattern.mode = .free
        rig.engine.synth1State.currentPattern.freeLengthBeats = 4
        rig.engine.synth1State.currentPattern.stepCount = 1
        rig.start(); rig.render(22050); rig.on(60); rig.render(11025)
        rig.engine.synth1State.currentPattern.mode = .pattern
        let pattern = rig.engine.synth1State.currentPattern
        XCTAssertEqual(pattern.mode, .pattern)
        let note = try XCTUnwrap(pattern.freeNotes?.first)
        XCTAssertEqual(note.startBeat, 1, accuracy: 0.0001)
        XCTAssertEqual(note.durationBeats, 0.5, accuracy: 0.0001)
        XCTAssertNoThrow(try FreeSynthPatternEditing.validate(pattern))
    }

    func testFreeRecordingWithoutHeldNotesFinalizesAtReachedSectionAndPreservesManualLength() {
        let rig = MIDIRecordingRig(); defer { rig.cleanup() }
        rig.engine.synth1State.currentPattern.mode = .free
        rig.engine.synth1State.currentPattern.freeLengthBeats = 1
        rig.engine.synth2State.currentPattern.mode = .free
        rig.engine.synth2State.currentPattern.freeLengthBeats = 32
        rig.start(); rig.render(44100 * 2) // Exactly four beats at 120 BPM.
        rig.engine.pollTelemetry()
        XCTAssertEqual(rig.engine.synth1State.currentPattern.durationBeats, 8, "Grow ahead while recording")
        rig.engine.isRecording = false
        XCTAssertEqual(rig.engine.synth1State.currentPattern.durationBeats, 4)
        XCTAssertEqual(rig.engine.synth2State.currentPattern.durationBeats, 32)
    }

    func testRecordingCapacityFailureIsVisibleAndStopsWithoutDiscardingStoredNotes() {
        let rig = MIDIRecordingRig(); defer { rig.cleanup() }
        rig.engine.synth1State.currentPattern.mode = .free
        rig.start(); rig.render(4410)
        rig.engine.synth1State.currentPattern.freeNotes = (1...FreeSynthPatternEditing.capacity).map {
            .init(id: UInt32($0), midiNote: 60, startBeat: 0, durationBeats: 0.01)
        }
        rig.on(64)
        XCTAssertFalse(rig.engine.isRecording); XCTAssertFalse(rig.engine.clock.isPlaying)
        XCTAssertNotNil(rig.engine.recordingError)
        XCTAssertEqual(rig.engine.synth1State.currentPattern.freeNotes?.count, FreeSynthPatternEditing.capacity)
    }

}
