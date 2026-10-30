import XCTest
@testable import RedbirdCore

final class PatternShiftTests: XCTestCase {
    func testFreeShiftKeepsSeamDurationAndInverseRestoresIdentity() throws {
        let original = TB303Pattern(freeNotes: [.init(id: 7, midiNote: 60, startBeat: 3.5, durationBeats: 0.5, velocity: 0.42, isAccent: true)])
        var pattern = original
        PatternOperations.shiftTB303(pattern: &pattern, steps: 1)
        let notes = FreeSynthPatternEditing.audibleNotes(pattern)
        XCTAssertEqual(notes.count, 2)
        XCTAssertEqual(notes.map(\.durationBeats).reduce(0,+), 0.5, accuracy: 1e-10)
        let head = try XCTUnwrap(notes.first { $0.id == 7 })
        let tail = try XCTUnwrap(notes.first { $0.startBeat == 0 })
        XCTAssertEqual(head.startBeat, 3.75)
        XCTAssertEqual(head.durationBeats, 0.25)
        XCTAssertEqual(tail.durationBeats, 0.25)
        XCTAssertEqual(tail.legatoFromID, head.id)
        XCTAssertTrue(tail.legatoFromPreviousLoop)
        XCTAssertTrue(notes.allSatisfy { $0.velocity == 0.42 && $0.isAccent })
        try FreeSynthPatternEditing.validate(pattern)
        pattern = try JSONDecoder().decode(TB303Pattern.self, from: JSONEncoder().encode(pattern))
        PatternOperations.shiftTB303(pattern: &pattern, steps: -1)
        XCTAssertEqual(pattern, original)
    }

    func testFreeChordsRepeatedRotationNeverGrowAndPreserveHiddenContent() throws {
        let original = TB303Pattern(stepCount: 8, freeNotes: [
            .init(id: 1, midiNote: 60, startBeat: 1.75, durationBeats: 1),
            .init(id: 9, midiNote: 64, startBeat: 0.5, durationBeats: 0.25, velocity: 0.3),
            .init(id: 13, midiNote: 67, startBeat: 0.5, durationBeats: 0.25),
            .init(id: 20, midiNote: 72, startBeat: 3, durationBeats: 0.5)
        ], retainedDurationBeats: 4)
        var pattern = original
        for _ in 0..<100 {
            for _ in 0..<8 {
                PatternOperations.shiftTB303(pattern: &pattern, steps: 1)
                try FreeSynthPatternEditing.validate(pattern)
                let audible = FreeSynthPatternEditing.audibleNotes(pattern)
                XCTAssertEqual(audible.map(\.durationBeats).reduce(0,+), 0.75, accuracy: 1e-9)
                XCTAssertTrue((pattern.freeNotes?.count ?? 0) <= 7)
                XCTAssertEqual(pattern.freeNotes?.first { $0.id == 20 }, original.freeNotes?.last)
            }
            XCTAssertEqual(pattern, original)
        }
    }

    func testTripletFreeShiftUsesSequencerStepAndKeepsHiddenSteps() throws {
        var pattern = TB303Pattern(stepCount: 6, isTriplet: true, freeNotes: [.init(id: 1, midiNote: 60, startBeat: 0, durationBeats: 0.1)])
        let hidden = Array(pattern.steps.dropFirst(6))
        PatternOperations.shiftTB303(pattern: &pattern, steps: -1)
        XCTAssertEqual(try XCTUnwrap(pattern.freeNotes?.first).startBeat, 5.0/6, accuracy: 1e-9)
        XCTAssertEqual(Array(pattern.steps.dropFirst(6)), hidden)
        PatternOperations.shiftTB303(pattern: &pattern, steps: 1)
        XCTAssertEqual(try XCTUnwrap(pattern.freeNotes?.first).startBeat, 0)
    }
}

extension PatternShiftTests {
    func testEveryLegacyLengthRotatesActivePrefixWithGateAndSlideIntact() {
        for length in [1, 6, 16, 32, 64] {
            var pattern = TB303Pattern.empty()
            pattern.stepCount = length
            pattern.steps[length - 1].note = 7
            pattern.steps[length - 1].isRest = false
            pattern.steps[length - 1].isAccent = true
            pattern.steps[length - 1].isSlide = true
            pattern.steps[length - 1].gateFraction = 0.35
            let original = pattern
            XCTAssertTrue(PatternOperations.shiftTB303(pattern: &pattern, steps: 1))
            XCTAssertEqual(pattern.steps[0].note, 7)
            XCTAssertEqual(pattern.steps[0].gateFraction, 0.35)
            XCTAssertTrue(pattern.steps[0].isAccent && pattern.steps[0].isSlide)
            XCTAssertEqual(Array(pattern.steps.dropFirst(length)), Array(original.steps.dropFirst(length)))
            PatternOperations.shiftTB303(pattern: &pattern, steps: -1)
            XCTAssertEqual(pattern, original)
        }
    }

    func testEditInvalidatesSourceAndLaterShiftRetainsEditedVelocity() throws {
        var pattern = TB303Pattern(freeNotes: [.init(id: 1, midiNote: 60, startBeat: 3.5, durationBeats: 0.5)])
        PatternOperations.shiftTB303(pattern: &pattern, steps: 1)
        XCTAssertNotNil(pattern.shiftSource)
        pattern.freeNotes?[0].velocity = 0.25
        XCTAssertNil(pattern.shiftSource)
        PatternOperations.shiftTB303(pattern: &pattern, steps: -1)
        XCTAssertEqual(pattern.freeNotes?.first { $0.id == 1 }?.velocity, 0.25)
        try FreeSynthPatternEditing.validate(pattern)
        pattern.stepCount = 8
        XCTAssertNil(pattern.shiftSource)
    }

    func testSlidesRemainConnectedWhenRotatedAcrossSeam() throws {
        var pattern = TB303Pattern(freeNotes: [
            .init(id: 1, midiNote: 60, startBeat: 3.5, durationBeats: 0.5),
            .init(id: 2, midiNote: 64, startBeat: 0, durationBeats: 0.5, legatoFromID: 1, legatoFromPreviousLoop: true)
        ])
        PatternOperations.shiftTB303(pattern: &pattern, steps: 1)
        let arrival = try XCTUnwrap(pattern.freeNotes?.first { $0.id == 2 })
        let predecessor = try XCTUnwrap(pattern.freeNotes?.first { $0.id == arrival.legatoFromID })
        XCTAssertEqual(arrival.startBeat, 0.25)
        XCTAssertFalse(arrival.legatoFromPreviousLoop)
        XCTAssertEqual(predecessor.startBeat, 0)
        XCTAssertEqual(predecessor.durationBeats, 0.25)
        try FreeSynthPatternEditing.validate(pattern)
    }

    func testCapacityAndInvalidMetadataFailAtomically() throws {
        var pattern = TB303Pattern(freeNotes: (1...FreeSynthPatternEditing.capacity).map {
            .init(id: UInt32($0), midiNote: 60, startBeat: 3.5, durationBeats: 0.5)
        })
        let original = pattern
        XCTAssertFalse(PatternOperations.shiftTB303(pattern: &pattern, steps: 1))
        XCTAssertEqual(pattern, original)
        pattern = TB303Pattern(freeNotes: [.init(id: 1, midiNote: 60, startBeat: 0, durationBeats: 0.5)])
        pattern.shiftSource = .init(notes: pattern.freeNotes!, durationBeats: 4, offsetBeats: .nan)
        XCTAssertThrowsError(try FreeSynthPatternEditing.validate(pattern))
        let before = pattern.freeNotes
        XCTAssertFalse(PatternOperations.shiftTB303(pattern: &pattern, steps: 1))
        XCTAssertEqual(pattern.freeNotes, before)
    }
}

extension PatternShiftTests {
    func testTripletSeamPayloadPublishesAtEveryPatternLength() throws {
        for count in 2...64 {
            var pattern = TB303Pattern(stepCount: count, isTriplet: true, engineOverride: .mini3, freeNotes: [])
            let length = pattern.durationBeats
            pattern.freeNotes = [.init(id: 1, midiNote: 60, startBeat: length - 0.25, durationBeats: 0.25)]
            XCTAssertTrue(PatternOperations.shiftTB303(pattern: &pattern, steps: 1))
            let payload = try FixedSynthPattern(pattern: pattern)
            var fixed = FixedPattern(length: count, triplet: true); fixed.engineOverride = .mini3
            var rack = RackPatternSnapshot()
            let slot = PatternID(bank: 0, slot: 0)!
            rack.setPattern(fixed, unit: .tb303One, id: slot)
            rack.setSynthPattern(payload, unit: .tb303One, id: slot)
            XCTAssertNotNil(EngineMailbox().publishPatternSnapshot(rack), "triplet length \(count)")
        }
    }
}

extension PatternShiftTests {
    func testUneditedFreePreviewShiftsWithinFreeLengthRatherThanLegacyPrefix() throws {
        var pattern = TB303Pattern.empty()
        pattern.mode = .free; pattern.freeLengthBeats = 8
        pattern.steps[15].isRest = false
        PatternOperations.shiftTB303(pattern: &pattern, steps: 1)
        XCTAssertEqual(FreeSynthPatternEditing.audibleNotes(pattern).first?.startBeat, 4)
    }
}

extension PatternShiftTests {
    func testTripletEndpointRoundingDoesNotRejectValidShift() throws {
        var pattern = TB303Pattern(stepCount: 22, isTriplet: true,
            freeNotes: [.init(id: 1, midiNote: 60, startBeat: 1, durationBeats: 2.5)])
        try FreeSynthPatternEditing.validate(pattern)
        XCTAssertTrue(PatternOperations.shiftTB303(pattern: &pattern, steps: 1))
        XCTAssertEqual(pattern.freeNotes?.first?.startBeat ?? -1, 1 + 1.0/6, accuracy: 1e-12)
        try FreeSynthPatternEditing.validate(pattern)
    }
    func testFullLoopSelfLegatoStaysConnectedAfterShift() throws {
        var pattern = TB303Pattern(freeNotes: [.init(id: 1, midiNote: 60, startBeat: 0, durationBeats: 4, legatoFromID: 1, legatoFromPreviousLoop: true)])
        PatternOperations.shiftTB303(pattern: &pattern, steps: 1)
        let head = try XCTUnwrap(pattern.freeNotes?.first { $0.id == 1 })
        let tail = try XCTUnwrap(pattern.freeNotes?.first { $0.startBeat == 0 })
        XCTAssertEqual(head.legatoFromID, tail.id)
        XCTAssertFalse(head.legatoFromPreviousLoop)
        XCTAssertEqual(tail.legatoFromID, head.id)
        XCTAssertTrue(tail.legatoFromPreviousLoop)
        try FreeSynthPatternEditing.validate(pattern)
    }
    func testArbitraryFreeLegatoTimingPreparesAndPublishesWithoutRoundingRejection() throws {
        for extraCount in [0, 130] {
            let notes: [SynthNoteEvent] = [
                .init(id: 1, midiNote: 60, startBeat: 0.1, durationBeats: 0.6),
                .init(id: 2, midiNote: 64, startBeat: 0.7, durationBeats: 0.2, legatoFromID: 1)
            ] + (0..<extraCount).map { .init(id: UInt32($0 + 3), midiNote: 60, startBeat: 2, durationBeats: 0.25) }
            let pattern = TB303Pattern(freeNotes: notes)
            var rack = RackPatternSnapshot()
            rack.setSynthPattern(try FixedSynthPattern(pattern: pattern), unit: .tb303One, id: PatternID(bank: 0, slot: 0)!)
            XCTAssertNotNil(EngineMailbox().publishPatternSnapshot(rack), "extra notes \(extraCount)")
        }
    }
}

extension PatternShiftTests {
    func testContinuationIDsAreNotReassignedToAnotherNoteAcrossShifts() throws {
        var pattern = TB303Pattern(freeNotes: [
            .init(id: 10, midiNote: 60, startBeat: 3.6, durationBeats: 0.3),
            .init(id: 20, midiNote: 64, startBeat: 3.1, durationBeats: 0.4)
        ])
        PatternOperations.shiftTB303(pattern: &pattern, steps: 1)
        let firstTail = try XCTUnwrap(pattern.freeNotes?.first { $0.startBeat == 0 })
        XCTAssertEqual(firstTail.midiNote, 60)
        PatternOperations.shiftTB303(pattern: &pattern, steps: 2)
        let secondTail = try XCTUnwrap(pattern.freeNotes?.first { $0.startBeat == 0 })
        XCTAssertEqual(secondTail.midiNote, 64)
        XCTAssertNotEqual(firstTail.id, secondTail.id, "A playing continuation must not acquire another note's identity on refresh")
    }
}
