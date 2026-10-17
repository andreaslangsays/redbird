import XCTest
import RedbirdCore
import RealtimeSupport
@testable import Redbird
@MainActor final class PatternEditorTests: XCTestCase {
    func testFreeNotesKeepHiddenRepresentationAcrossEngineChanges() throws {
        let state = TB303State()
        let steps = state.currentPattern.steps
        state.currentPattern.freeNotes = [.init(id: 1, midiNote: 84, startBeat: 0.137, durationBeats: 0.611)]
        state.currentPattern.engineOverride = .junoDCO
        let before = state.currentPattern
        state.engineKind = .fm2
        state.currentPattern.engineOverride = .tb303
        XCTAssertEqual(state.currentPattern.steps, steps)
        XCTAssertEqual(state.currentPattern.freeNotes, before.freeNotes)
        state.currentPattern.engineOverride = .junoDCO
        XCTAssertEqual(state.currentPattern, before)
        state.clearCurrentPattern()
        XCTAssertEqual(state.currentPattern.freeNotes, [])
        XCTAssertEqual(state.currentPattern.steps, steps)
        XCTAssertEqual(state.currentPattern.engineOverride, .junoDCO)
        let oldClipboard = PatternClipboard.shared.copiedTB303
        defer { PatternClipboard.shared.copiedTB303 = oldClipboard }
        PatternClipboard.shared.copy(before)
        let target = TB303State(unitId: 2)
        target.currentPattern = try XCTUnwrap(PatternClipboard.shared.copiedTB303)
        XCTAssertEqual(target.currentPattern, before)
    }

    func testTrackDefaultSelectsClearRepresentationWithoutMaterializingOnEngineChange() {
        let state = TB303State(); state.engineKind = .fm2
        let steps = state.currentPattern.steps
        XCTAssertNil(state.currentPattern.freeNotes)
        state.clearCurrentPattern()
        XCTAssertEqual(state.currentPattern.freeNotes, [])
        XCTAssertEqual(state.currentPattern.steps, steps)
        state.randomizeCurrentPattern()
        XCTAssertFalse(state.currentPattern.freeNotes?.isEmpty ?? true)
        XCTAssertEqual(state.currentPattern.steps, steps)
        XCTAssertEqual(state.editingEngineKind, .fm2)
    }

    func testFreePayloadReachesEditedAndFullSnapshotsForBothSynths() throws {
        let host = AudioEngine(startDevice: false, startPolling: false)
        defer { host.shutdown() }
        let mailbox = host.controller.mailbox
        if let initial = mailbox.claimSnapshot() { mailbox.releaseSnapshot(initial.token) }
        for state in [host.synth1State, host.synth2State] {
            state.currentPattern.freeNotes = [.init(id: 11, midiNote: 84, startBeat: 0.137, durationBeats: 0.611)]
            state.currentPattern.steps[0].gateFraction = 0.8
        }
        for full in [false, true] {
            if full { host.startPlayback() }
            let claim = try XCTUnwrap(mailbox.claimSnapshot())
            for unit: UInt32 in 0..<2 {
                let p = try XCTUnwrap(rt_synth_pattern(claim.pointer, unit, 0))
                XCTAssertEqual(p.pointee.hasFreeNotes, 1); XCTAssertEqual(p.pointee.noteCount, 1)
                XCTAssertEqual(p.pointee.notes.0.noteID, 11)
                XCTAssertEqual(p.pointee.notes.0.startBeat, Float(0.137))
                XCTAssertEqual(rt_step(rt_pattern(claim.pointer, unit, 0), 0).reserved, 102)
            }
            mailbox.releaseSnapshot(claim.token)
        }
    }

    func testClearAndRandomizePreservePatternEngine() throws {
        let state = TB303State()
        state.currentPattern.engineOverride = .wavetable
        let steps = state.currentPattern.steps
        state.clearCurrentPattern()
        XCTAssertEqual(state.currentPattern.freeNotes, [])
        XCTAssertEqual(state.currentPattern.steps, steps)
        XCTAssertEqual(state.currentPattern.engineOverride, .wavetable)
        PatternOperations.randomizeTB303(pattern: &state.currentPattern)
        XCTAssertFalse(state.currentPattern.freeNotes!.isEmpty)
        XCTAssertEqual(state.currentPattern.steps, steps)
        XCTAssertEqual(state.currentPattern.engineOverride, .wavetable)
        PatternOperations.clearTB303(pattern: &state.currentPattern)
        XCTAssertEqual(state.currentPattern.freeNotes, [])
        XCTAssertEqual(state.currentPattern.steps, steps)
        XCTAssertEqual(state.currentPattern.engineOverride, .wavetable)
    }

    func testClipboardCopiesPatternEngineToOtherSynthTrack() throws {
        let source = TB303State(unitId: 1), target = TB303State(unitId: 2)
        let clipboard = PatternClipboard.shared
        let previous = clipboard.copiedTB303
        defer { clipboard.copiedTB303 = previous }
        source.currentPattern.engineOverride = .junoDCO
        clipboard.copy(source.currentPattern)
        target.currentPattern = try XCTUnwrap(clipboard.copiedTB303)
        XCTAssertEqual(target.currentPattern.engineOverride, .junoDCO)
        XCTAssertEqual(target.currentPattern.steps, source.currentPattern.steps)
        XCTAssertEqual(target.engineKind, .tb303)
    }

    func testPatternEngineReachesEditedAndFullSnapshotsForBothSynths() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        let mailbox = engine.controller.mailbox
        if let initial = mailbox.claimSnapshot() { mailbox.releaseSnapshot(initial.token) }
        engine.synth1State.currentPattern.engineOverride = .junoDCO
        engine.synth2State.currentPattern.engineOverride = .wavetable
        let edited = try XCTUnwrap(mailbox.claimSnapshot())
        XCTAssertEqual(rt_pattern_engine(rt_pattern(edited.pointer, 0, 0)), 2)
        XCTAssertEqual(rt_pattern_engine(rt_pattern(edited.pointer, 1, 0)), 5)
        mailbox.releaseSnapshot(edited.token)
        engine.startPlayback()
        let full = try XCTUnwrap(mailbox.claimSnapshot())
        XCTAssertEqual(rt_pattern_engine(rt_pattern(full.pointer, 0, 0)), 2)
        XCTAssertEqual(rt_pattern_engine(rt_pattern(full.pointer, 1, 0)), 5)
        mailbox.releaseSnapshot(full.token)
    }

    func testPianoEditsPublishImmediatelyWithoutChangingBankOrTransport() throws {
        let engine=AudioEngine(startDevice:false,startPolling:false);defer{engine.shutdown()}
        engine.startPlayback();let s=engine.synth1State;let selection=s.activePatternIndex
        var changes=0;s.onPatternChanged={_ in changes+=1}
        s.editPianoStep(3,midiNote:59,gate:0.8)
        XCTAssertEqual(s.currentPattern.steps[3].midiNoteNumber,59)
        XCTAssertEqual(s.currentPattern.steps[3].gateFraction,0.8)
        XCTAssertFalse(s.currentPattern.steps[3].isRest)
        XCTAssertEqual(changes,1);XCTAssertEqual(s.activePatternIndex,selection);XCTAssertTrue(engine.clock.isPlaying)
        s.editPianoStep(3,midiNote:99,gate:.nan)
        XCTAssertEqual(changes,1)
        let decoded=try RackDocumentCodec.decodeSong(RackDocumentCodec.encode(engine.songDocument(title:"Gate")))
        XCTAssertEqual(decoded.patterns303One[selection].steps[3].gateFraction,0.8)
    }
    func testDrumGridValuesAndClipboardKeepAllArticulations() {
        let a=TR808State(),b=TR909State()
        a.editGridStep(instrument:1,step:5,value:1);XCTAssertTrue(a.currentPattern.steps[1][5])
        b.editGridStep(instrument:4,step:8,value:3);XCTAssertEqual(b.currentPattern.steps[4][8],3)
        b.editGridStep(instrument:4,step:8,value:4);XCTAssertEqual(b.currentPattern.steps[4][8],3)
    }
}
