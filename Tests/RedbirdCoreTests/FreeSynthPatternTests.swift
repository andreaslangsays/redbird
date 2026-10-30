import XCTest
@testable import RedbirdCore

final class FreeSynthPatternTests: XCTestCase {
    private func note(_ id: UInt32 = 1, start: Double = 0.137, duration: Double = 0.611, from: UInt32? = nil) -> SynthNoteEvent {
        SynthNoteEvent(id: id, midiNote: 60, startBeat: start, durationBeats: duration, velocity: 0.7, isAccent: true, legatoFromID: from)
    }

    func testFreeNotesRoundTripAndRejectInvalidData() throws {
        var p = TB303Pattern()
        p.engineOverride = .junoDCO
        p.freeNotes = [note(), note(2)] // Same pitch/time, independent identities.
        let document = RackPatternDocument(bass: p)
        XCTAssertEqual(document.version, 2)
        let decoded = try RackDocumentCodec.decodePattern(RackDocumentCodec.encode(document))
        XCTAssertEqual(decoded.bass, p)
        XCTAssertEqual(decoded.bass?.freeNotes?.first?.startBeat, 0.137)
        XCTAssertEqual(decoded.bass?.freeNotes?.first?.durationBeats, 0.611)
        let bad: [[SynthNoteEvent]] = [
            [note(0)], [note(), note()], [note(start: -.leastNonzeroMagnitude)],
            [note(start: .nan)], [note(start: .infinity)], [note(duration: 0)],
            [note(duration: -.leastNonzeroMagnitude)], [note(duration: .nan)],
            [note(duration: .infinity)], [note(start: 3.8, duration: 0.3)],
            [note(start: 4, duration: .leastNonzeroMagnitude)],
            [note(from: 99)], [note(from: 0)], [note(from: 1)],
            [note(1, from: 2), note(2, from: 1)],
            [SynthNoteEvent(id: 1, midiNote: 128, startBeat: 0, durationBeats: 1)],
            [SynthNoteEvent(id: 1, midiNote: 60, startBeat: 0, durationBeats: 1, velocity: .nan)],
            [SynthNoteEvent(id: 1, midiNote: 60, startBeat: 0, durationBeats: 1, velocity: 0)],
            [SynthNoteEvent(id: 1, midiNote: 60, startBeat: 0, durationBeats: 1, velocity: 1.01)]
        ]
        for notes in bad {
            p.freeNotes = notes
            XCTAssertThrowsError(try FreeSynthPatternEditing.validate(p), "\(notes)")
            XCTAssertThrowsError(try FixedSynthPattern(pattern: p))
        }
        p.freeNotes = (1...FreeSynthPatternEditing.capacity).map { note(UInt32($0)) }
        XCTAssertNoThrow(try FreeSynthPatternEditing.validate(p))
        p.freeNotes?.append(note(UInt32(FreeSynthPatternEditing.capacity + 1)))
        XCTAssertThrowsError(try FreeSynthPatternEditing.validate(p))
    }

    func testNilAndEmptyAreDifferentAndVersionOneRejectsFreeNotes() throws {
        var p = TB303Pattern.empty()
        let legacy = RackPatternDocument(bass: p)
        XCTAssertEqual(legacy.version, 1)
        XCTAssertNil(try RackDocumentCodec.decodePattern(RackDocumentCodec.encode(legacy)).bass?.freeNotes)
        p.freeNotes = []
        let empty = RackPatternDocument(bass: p)
        XCTAssertEqual(empty.version, 2)
        XCTAssertEqual(try RackDocumentCodec.decodePattern(RackDocumentCodec.encode(empty)).bass?.freeNotes, [])
        var lie = empty; lie.version = 1
        XCTAssertThrowsError(try lie.validate())
        // Decode independently of the encoder so validation cannot be bypassed.
        let encoder = JSONEncoder()
        XCTAssertThrowsError(try RackDocumentCodec.decodePattern(encoder.encode(lie)))
        lie.version = 99
        XCTAssertThrowsError(try RackDocumentCodec.decodePattern(encoder.encode(lie)))
    }

    func testMaterializePreservesStepsAndLegato() throws {
        var p = TB303Pattern.empty()
        p.stepCount = 6; p.engineOverride = .fm2
        p.steps[0] = TB303Step(stepIndex: 0, note: 0, isAccent: true, isSlide: true)
        p.steps[1] = TB303Step(stepIndex: 1, note: 7, isSlide: true)
        p.steps[2] = TB303Step(stepIndex: 2, note: 3, isSlide: true)
        p.steps[3] = TB303Step(stepIndex: 3, note: 5) // Retriggers despite previous slide.
        p.steps[3].gateFraction = 0.8
        p.steps[4] = TB303Step(stepIndex: 4, note: 6, isSlide: true) // Previous gate already off.
        let displayed = FreeSynthPatternEditing.displayNotes(p)
        XCTAssertNil(p.freeNotes, "Display must be pure")
        XCTAssertEqual(displayed.map(\.id), [1, 2, 3, 4, 5])
        XCTAssertEqual(displayed.map(\.legatoFromID), [nil, 1, 2, nil, nil])
        XCTAssertEqual(displayed.map(\.startBeat), [0, 0.25, 0.5, 0.75, 1])
        XCTAssertEqual(displayed[0].durationBeats, 0.25)
        XCTAssertEqual(displayed[3].durationBeats, 0.20078740157480315, accuracy: 1e-12)
        XCTAssertEqual(p.steps[3].gateFraction, 0.8)
        XCTAssertTrue(displayed[0].isAccent)
        XCTAssertEqual(displayed[1].midiNote, 43)
        let materialized = FreeSynthPatternEditing.materialize(p)
        XCTAssertEqual(materialized.freeNotes, displayed)
        XCTAssertEqual(materialized.steps, p.steps)
        XCTAssertEqual(materialized.engineOverride, .fm2)
        XCTAssertEqual(FreeSynthPatternEditing.materialize(materialized), materialized)
        XCTAssertNoThrow(try FreeSynthPatternEditing.validate(materialized))
        p.isTriplet = true
        XCTAssertEqual(p.durationBeats, 1)
        XCTAssertEqual(FreeSynthPatternEditing.displayNotes(p)[1].startBeat, 1.0 / 6)
    }

    func testLegacySlideRequiresHeldGateAndPausesBreakModernLegato() {
        var p = TB303Pattern.empty(); p.stepCount = 4
        p.steps[0].isRest = false; p.steps[0].gateFraction = 1
        p.steps[1].isRest = false; p.steps[1].isSlide = true
        p.steps[2].isSlide = true // Silent rest slide is not a modern sounding note.
        p.steps[3].isRest = false; p.steps[3].isSlide = true
        XCTAssertEqual(FreeSynthPatternEditing.displayNotes(p).map(\.legatoFromID), [nil, 1, nil])
        XCTAssertNil(p.freeNotes)
        XCTAssertEqual(p.steps[0].gateFraction, 1)
    }

    func testOrdinaryEncodedFullGatePredecessorPreservesSlide() throws {
        for gate: Float in [1, 0.999, 0.99, 0.8] {
            var p = TB303Pattern.empty(); p.stepCount = 2
            p.steps[0].isRest = false; p.steps[0].gateFraction = gate
            p.steps[1].isRest = false; p.steps[1].isSlide = true
            let materialized = FreeSynthPatternEditing.materialize(p)
            let notes = try XCTUnwrap(materialized.freeNotes)
            // 1 and .999 both encode to 127; .99 encodes to 126 and .8 to 102.
            XCTAssertEqual(notes[1].legatoFromID, gate >= 0.999 ? 1 : nil, "gate \(gate)")
            XCTAssertFalse(notes[1].legatoFromPreviousLoop)
            if gate >= 0.999 { XCTAssertEqual(notes[0].durationBeats, 0.25) }
            XCTAssertEqual(materialized.steps, p.steps)
            XCTAssertEqual(materialized.steps[0].gateFraction, gate)
            XCTAssertNil(p.freeNotes)
            XCTAssertNoThrow(try FreeSynthPatternEditing.validate(materialized))
        }
    }

    func testOrdinaryEncodedFullGatePredecessorPreservesLoopEdgeSlide() throws {
        for triplet in [false, true] {
            for gate: Float in [1, 0.999, 0.99] {
                var p = TB303Pattern.empty(); p.stepCount = 2; p.isTriplet = triplet
                p.steps[0].isRest = false; p.steps[0].isSlide = true
                p.steps[1].isRest = false; p.steps[1].gateFraction = gate
                let materialized = FreeSynthPatternEditing.materialize(p)
                let notes = try XCTUnwrap(materialized.freeNotes)
                let held = gate >= 0.999
                XCTAssertEqual(notes[0].legatoFromID, held ? 2 : nil, "gate \(gate), triplet \(triplet)")
                XCTAssertEqual(notes[0].legatoFromPreviousLoop, held)
                XCTAssertNil(notes[1].legatoFromID, "The arriving ordinary step retriggers")
                XCTAssertEqual(materialized.steps, p.steps)
                XCTAssertNoThrow(try FreeSynthPatternEditing.validate(materialized))
                let payload = try FixedSynthPattern(pattern: materialized)
                XCTAssertEqual(payload.storage.notes.0.flags, held ? 2 : 0)
                p.steps[1].isRest = true
                let afterRest = FreeSynthPatternEditing.displayNotes(p)
                XCTAssertNil(afterRest[0].legatoFromID)
                XCTAssertFalse(afterRest[0].legatoFromPreviousLoop)
            }
        }
    }

    func testMaterializedLoopLegatoAndSelfWrapValidateAndRoundTrip() throws {
        var p = TB303Pattern.empty(); p.stepCount = 2
        for i in 0..<2 { p.steps[i].isRest = false; p.steps[i].isSlide = true }
        let materialized = FreeSynthPatternEditing.materialize(p)
        let notes = try XCTUnwrap(materialized.freeNotes)
        XCTAssertEqual(notes[0].legatoFromID, 2)
        XCTAssertTrue(notes[0].legatoFromPreviousLoop)
        XCTAssertEqual(notes[1].legatoFromID, 1)
        XCTAssertFalse(notes[1].legatoFromPreviousLoop)
        XCTAssertNoThrow(try FreeSynthPatternEditing.validate(materialized))
        XCTAssertEqual(try RackDocumentCodec.decodePattern(RackDocumentCodec.encode(RackPatternDocument(bass: materialized))).bass, materialized)
        p.stepCount = 1
        let selfWrap = FreeSynthPatternEditing.materialize(p)
        XCTAssertEqual(selfWrap.freeNotes?.first?.legatoFromID, 1)
        XCTAssertEqual(selfWrap.freeNotes?.first?.legatoFromPreviousLoop, true)
        XCTAssertNoThrow(try FreeSynthPatternEditing.validate(selfWrap))
        let fixed = try FixedSynthPattern(pattern: selfWrap)
        XCTAssertEqual(fixed.storage.notes.0.flags, 6) // prior-loop link + seamless transfer
        for mutation in 0..<4 {
            var invalid = materialized
            switch mutation {
            case 0: invalid.freeNotes![0].startBeat = 0.01; invalid.freeNotes![0].durationBeats = 0.2
            case 1: invalid.freeNotes![1].durationBeats = 0.1
            case 2: invalid.freeNotes![0].legatoFromID = nil
            default: invalid.freeNotes![0].legatoFromID = 99
            }
            XCTAssertThrowsError(try FreeSynthPatternEditing.validate(invalid))
        }
        let olderNote = Data("{\"id\":1,\"midiNote\":60,\"startBeat\":0,\"durationBeats\":1,\"velocity\":1,\"isAccent\":false}".utf8)
        XCTAssertFalse(try JSONDecoder().decode(SynthNoteEvent.self, from: olderNote).legatoFromPreviousLoop)
    }

    func testClearAndRandomizePreserveTheHiddenRepresentation() throws {
        var p = TB303Pattern(); p.stepCount = 7; p.isTriplet = true
        p.engineOverride = .wavetable; p.freeNotes = [note()]
        let steps = p.steps
        PatternOperations.clearTB303(pattern: &p)
        XCTAssertEqual(p.freeNotes, []); XCTAssertEqual(p.steps, steps)
        XCTAssertEqual(p.stepCount, 7); XCTAssertTrue(p.isTriplet)
        PatternOperations.randomizeTB303(pattern: &p)
        XCTAssertFalse(try XCTUnwrap(p.freeNotes).isEmpty); XCTAssertEqual(p.steps, steps)
        XCTAssertEqual(p.engineOverride, .wavetable)
        p.engineOverride = .tb303
        let notes = p.freeNotes
        PatternOperations.clearTB303(pattern: &p)
        XCTAssertTrue(p.steps.allSatisfy(\.isRest)); XCTAssertEqual(p.freeNotes, notes)
        PatternOperations.randomizeTB303(pattern: &p)
        XCTAssertFalse(p.steps[0].isRest); XCTAssertEqual(p.freeNotes, notes)
    }

    func testShorteningRetainsFreeNotesAndPlaybackClipsEndsAndDanglingLinks() throws {
        var p = TB303Pattern()
        p.freeNotes = [note(1, start: 0.8, duration: 0.5), note(2, start: 1.2, duration: 0.2), note(3, start: 0, duration: 0.2, from: 2)]
        let steps = p.steps
        let original = p.freeNotes
        p.stepCount = 4
        XCTAssertEqual(p.freeNotes, original)
        let audible = FreeSynthPatternEditing.audibleNotes(p)
        XCTAssertEqual(audible.map(\.id), [1, 3])
        XCTAssertEqual(audible[0].durationBeats, 0.2, accuracy: 0.000001)
        XCTAssertNil(audible[1].legatoFromID)
        XCTAssertEqual(p.steps, steps)
        XCTAssertNoThrow(try FreeSynthPatternEditing.validate(p))
        p.isTriplet = true
        XCTAssertEqual(FreeSynthPatternEditing.audibleNotes(p).map(\.id), [3])
        XCTAssertEqual(p.freeNotes, original)
    }
}
