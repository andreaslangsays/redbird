import XCTest
@testable import RedbirdCore

final class ExtendedPatternModelTests: XCTestCase {
    func testEveryInstrumentRetainsHiddenStepsAndHasIndependentSlotLengths() throws {
        var synth = TB303Pattern.empty(); synth.stepCount = 64
        XCTAssertEqual(synth.steps.count, 64)
        guard synth.steps.count == 64 else { return }
        synth.steps[63].isRest = false
        var drum8 = TR808Pattern(); drum8.stepCount = 48
        drum8.setStep(instrument: 1, step: 47, on: true)
        var drum9 = TR909Pattern(); drum9.stepCount = 64
        drum9.setStep(instrument: 1, step: 63, value: 3)
        synth.stepCount = 3; drum8.stepCount = 3; drum9.stepCount = 3
        synth.stepCount = 64; drum8.stepCount = 48; drum9.stepCount = 64
        XCTAssertFalse(synth.steps[63].isRest)
        XCTAssertTrue(drum8.isStepTriggered(instrument: 1, step: 47))
        XCTAssertEqual(drum9.getStep(instrument: 1, step: 63), 3)
        for document in [RackPatternDocument(bass: synth), RackPatternDocument(drum808: drum8), RackPatternDocument(drum909: drum9)] {
            XCTAssertEqual(try RackDocumentCodec.decodePattern(RackDocumentCodec.encode(document)), document)
        }
        let slots = [TB303Pattern(), synth, TB303Pattern(stepCount: 17)]
        XCTAssertEqual(slots.map(\.stepCount), [16, 64, 17])
    }

    func testLegacyArraysDecodeWithOriginalLengthAndEmptyExtension() throws {
        let old = TR808Pattern(steps: (0..<12).map { _ in Array(repeating: true, count: 16) }, stepCount: 7)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
        object["steps"] = (0..<12).map { _ in Array(repeating: true, count: 16) }
        let decoded = try JSONDecoder().decode(TR808Pattern.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(decoded.stepCount, 7)
        XCTAssertEqual(decoded.steps[0].count, 64)
        guard decoded.steps[0].count == 64 else { return }
        XCTAssertTrue(decoded.steps[0][15]); XCTAssertFalse(decoded.steps[0][16])
    }
    func testFreeLengthAndNormalLengthRemainIndependentAndDormantNotesRoundTrip() throws {
        var p = TB303Pattern.empty()
        p.stepCount = 48
        p.mode = .free; p.freeLengthBeats = 3600
        p.freeNotes = [SynthNoteEvent(id: 1, midiNote: 60, startBeat: 3500, durationBeats: 4)]
        p.freeLengthBeats = 4
        XCTAssertEqual(p.durationBeats, 4)
        XCTAssertEqual(p.freeNotes?.count, 1)
        XCTAssertTrue(FreeSynthPatternEditing.audibleNotes(p).isEmpty)
        XCTAssertNoThrow(try FreeSynthPatternEditing.validate(p))
        let decoded = try XCTUnwrap(RackDocumentCodec.decodePattern(RackDocumentCodec.encode(RackPatternDocument(bass: p))).bass)
        XCTAssertEqual(decoded, p)
        p = decoded; p.freeLengthBeats = 3600
        XCTAssertEqual(FreeSynthPatternEditing.audibleNotes(p).first?.startBeat, 3500)
        p.mode = .pattern
        XCTAssertEqual(p.durationBeats, 12)
        XCTAssertEqual(p.stepCount, 48)
        p.mode = .free
        XCTAssertEqual(p.durationBeats, 3600)
    }

    func testRetainedNotesAreClippedOnlyForPlaybackAndMalformedDataStillFails() throws {
        var p = TB303Pattern.empty()
        p.freeNotes = [SynthNoteEvent(id: 1, midiNote: 60, startBeat: 0.8, durationBeats: 1),
                       SynthNoteEvent(id: 2, midiNote: 62, startBeat: 1.8, durationBeats: 0.2, legatoFromID: 1)]
        let original = p.freeNotes
        p.stepCount = 4
        XCTAssertEqual(p.freeNotes, original)
        let audible = FreeSynthPatternEditing.audibleNotes(p)
        XCTAssertEqual(audible.count, 1)
        XCTAssertEqual(audible[0].durationBeats, 0.2, accuracy: 0.000001)
        XCTAssertNoThrow(try FreeSynthPatternEditing.validate(p))
        p.stepCount = 16
        XCTAssertEqual(FreeSynthPatternEditing.audibleNotes(p), original)
        var invalid = TB303Pattern.empty()
        invalid.freeNotes = original?.map { var n = $0; n.startBeat += 4; return n }
        XCTAssertThrowsError(try FreeSynthPatternEditing.validate(invalid))
        invalid.mode = .free; invalid.freeLengthBeats = 3601
        XCTAssertThrowsError(try FreeSynthPatternEditing.validate(invalid))
    }

    func testSongKeepsEveryUnitsSlotLengthsAndDormantContent() throws {
        var bass1 = Array(repeating: TB303Pattern.empty(), count: 32)
        var bass2 = bass1
        var drums8 = Array(repeating: TR808Pattern(), count: 32)
        var drums9 = Array(repeating: TR909Pattern(), count: 32)
        bass1[0].stepCount = 17; bass1[1].stepCount = 48
        bass2[0].stepCount = 32; bass2[1].stepCount = 64
        bass1[1].mode = .free; bass1[1].freeLengthBeats = 240
        bass1[1].freeNotes = [.init(id: 1, midiNote: 64, startBeat: 200, durationBeats: 1)]
        bass1[1].freeLengthBeats = 4
        drums8[0].stepCount = 17; drums8[1].stepCount = 48
        drums9[0].stepCount = 32; drums9[1].stepCount = 64
        let parameters = ParameterID.allCases.compactMap { id -> StoredParameter? in
            guard let native = id.nativeParameter else { return nil }
            return StoredParameter(address: UInt32(native.rawValue), value: native.defaultValue)
        }
        let song = RackSongDocument(title: "Independent slots", patterns303One: bass1, patterns303Two: bass2,
                                   patterns808: drums8, patterns909: drums9, selections: [1, 0, 1, 0], parameters: parameters)
        XCTAssertEqual(song.version, 3)
        let decoded = try RackDocumentCodec.decodeSong(RackDocumentCodec.encode(song))
        XCTAssertEqual(decoded, song)
        XCTAssertEqual(decoded.patterns303One.prefix(2).map(\.stepCount), [17, 48])
        XCTAssertEqual(decoded.patterns303Two.prefix(2).map(\.stepCount), [32, 64])
        XCTAssertEqual(decoded.patterns808.prefix(2).map(\.stepCount), [17, 48])
        XCTAssertEqual(decoded.patterns909.prefix(2).map(\.stepCount), [32, 64])
        XCTAssertEqual(decoded.patterns303One[2].stepCount, 16)
    }

    func testLegacySynthMissingModeAndLengthDefaultsWithoutDiscardingExplicitLength() throws {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(TB303Pattern.empty())) as? [String: Any])
        object.removeValue(forKey: "mode")
        object["steps"] = Array((object["steps"] as! [[String: Any]]).prefix(16))
        object["stepCount"] = 7
        let old = try JSONDecoder().decode(TB303Pattern.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(old.stepCount, 7); XCTAssertEqual(old.mode, .pattern); XCTAssertNil(old.freeLengthBeats)
        XCTAssertEqual(old.steps.count, 64); XCTAssertTrue(old.steps[63].isRest)
        object.removeValue(forKey: "stepCount")
        let missing = try JSONDecoder().decode(TB303Pattern.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(missing.stepCount, 16)
        object["mode"] = "unknown"
        XCTAssertThrowsError(try JSONDecoder().decode(TB303Pattern.self, from: JSONSerialization.data(withJSONObject: object)))
    }

    func testClippedPredecessorCannotCreateNewLoopLegatoAtShortenedEnd() throws {
        var p = TB303Pattern.empty()
        p.freeNotes = [.init(id: 1, midiNote: 60, startBeat: 0, durationBeats: 0.5, legatoFromID: 2, legatoFromPreviousLoop: true),
                       .init(id: 2, midiNote: 64, startBeat: 0.5, durationBeats: 3.5)]
        p.stepCount = 4
        XCTAssertNoThrow(try FreeSynthPatternEditing.validate(p))
        let clipped = FreeSynthPatternEditing.audibleNotes(p)
        XCTAssertNil(clipped[0].legatoFromID)
        XCTAssertFalse(clipped[0].legatoFromPreviousLoop)
        p.stepCount = 16
        XCTAssertEqual(FreeSynthPatternEditing.audibleNotes(p)[0].legatoFromID, 2)
    }

    func testLongAuthoredNotesAndLegacyProjectionUse64StepsWithoutRepeating() throws {
        var legacy = TB303Pattern.empty(); legacy.stepCount = 64
        legacy.steps[63].isRest = false
        legacy.mode = .free; legacy.freeLengthBeats = 3600
        let projected = FreeSynthPatternEditing.materialize(legacy)
        XCTAssertEqual(projected.mode, .free)
        XCTAssertEqual(projected.freeLengthBeats, 3600)
        XCTAssertEqual(projected.freeNotes?.count, 1)
        XCTAssertEqual(projected.freeNotes?.first?.startBeat, 15.75)
        XCTAssertNoThrow(try FreeSynthPatternEditing.validate(projected))
        var song = projected
        song.freeNotes = (1...1024).map { .init(id: UInt32($0), midiNote: 60, startBeat: Double($0) * 3, durationBeats: 0.5) }
        let document = RackPatternDocument(bass: song)
        XCTAssertEqual(document.version, 3)
        XCTAssertEqual(try RackDocumentCodec.decodePattern(RackDocumentCodec.encode(document)).bass, song)
        var obsoleteVersion = document; obsoleteVersion.version = 2
        XCTAssertThrowsError(try obsoleteVersion.validate())
    }

    func testPatternOperationsKeep64StepStorageAndHiddenContent() throws {
        var bass = TB303Pattern.empty(); bass.stepCount = 32
        bass.steps[31].isRest = false; bass.steps[63].note = 7
        PatternOperations.shiftTB303(pattern: &bass, steps: 1)
        XCTAssertFalse(bass.steps[0].isRest); XCTAssertEqual(bass.steps[63].note, 7)
        var drum8 = TR808Pattern(); drum8.stepCount = 32; drum8.isTriplet = true
        drum8.setStep(instrument: 1, step: 31, on: true); drum8.setStep(instrument: 2, step: 63, on: true)
        PatternOperations.shiftTR808(pattern: &drum8, steps: 1)
        XCTAssertEqual(drum8.steps[0].count, 64)
        guard drum8.steps[0].count == 64 else { return }
        XCTAssertTrue(drum8.isStepTriggered(instrument: 1, step: 0)); XCTAssertTrue(drum8.isStepTriggered(instrument: 2, step: 63))
        var drum9 = TR909Pattern(); drum9.stepCount = 32
        drum9.setStep(instrument: 1, step: 31, value: 3); drum9.setStep(instrument: 2, step: 63, value: 2)
        PatternOperations.shiftTR909(pattern: &drum9, steps: 1)
        XCTAssertEqual(drum9.steps[0].count, 64)
        guard drum9.steps[0].count == 64 else { return }
        XCTAssertEqual(drum9.getStep(instrument: 1, step: 0), 3); XCTAssertEqual(drum9.getStep(instrument: 2, step: 63), 2)
        for document in [RackPatternDocument(bass: bass), RackPatternDocument(drum808: drum8), RackPatternDocument(drum909: drum9)] { XCTAssertNoThrow(try document.validate()) }
        PatternOperations.clearTR808(pattern: &drum8); PatternOperations.clearTR909(pattern: &drum9)
        XCTAssertEqual(drum8.stepCount, 32); XCTAssertTrue(drum8.isTriplet); XCTAssertEqual(drum9.stepCount, 32)
        bass.stepCount = 64; drum8.stepCount = 64; drum9.stepCount = 64
        PatternOperations.randomizeTB303(pattern: &bass)
        PatternOperations.randomizeTR808(pattern: &drum8); PatternOperations.randomizeTR909(pattern: &drum9)
        XCTAssertFalse(bass.steps[48].isRest)
        XCTAssertTrue(drum8.isStepTriggered(instrument: 1, step: 48))
        XCTAssertEqual(drum9.getStep(instrument: 1, step: 48), 2)
        XCTAssertEqual(drum8.stepCount, 64); XCTAssertEqual(drum9.stepCount, 64)
    }

}
