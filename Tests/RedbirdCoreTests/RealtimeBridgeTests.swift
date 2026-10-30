import XCTest
import Dispatch
@testable import RedbirdCore
import RealtimeSupport

final class RealtimeBridgeTests: XCTestCase {
    func testSynthSnapshotOwnershipAndCapacity() throws {
        XCTAssertEqual(MemoryLayout<RTSynthNote>.size, 24)
        XCTAssertEqual(MemoryLayout<RTSynthPattern>.size, 3216)
        XCTAssertEqual(MemoryLayout<RTPattern>.size, 1056, "64-step payload")
        var p = TB303Pattern.empty()
        p.freeNotes = (1...128).map { SynthNoteEvent(id: UInt32($0), midiNote: 60, startBeat: 0.137, durationBeats: 0.611) }
        let fixed = try FixedSynthPattern(pattern: p)
        XCTAssertEqual(fixed.storage.hasFreeNotes, 1); XCTAssertEqual(fixed.storage.noteCount, 128)
        var rack = RackPatternSnapshot()
        rack.setSynthPattern(fixed, unit: .tb303Two, id: PatternID(bank: 3, slot: 7)!)
        let mailbox = EngineMailbox()
        XCTAssertNotNil(mailbox.publishPatternSnapshot(rack))
        let claim = try XCTUnwrap(mailbox.claimSnapshot())
        defer { mailbox.releaseSnapshot(claim.token) }
        var copied = RTRackSnapshot(); rt_copy_rack(&copied, claim.pointer)
        p.freeNotes = []
        rack.setSynthPattern(try FixedSynthPattern(pattern: p), unit: .tb303Two, id: PatternID(bank: 3, slot: 7)!)
        XCTAssertNotNil(mailbox.publishPatternSnapshot(rack))
        XCTAssertEqual(rt_synth_pattern(claim.pointer, 1, 31)?.pointee.noteCount, 128)
        XCTAssertEqual(rt_synth_pattern(&copied, 1, 31)?.pointee.noteCount, 128)
        for unit: UInt32 in [2, 3, .max] { XCTAssertNil(rt_synth_pattern(&copied, unit, 0)) }
        XCTAssertNil(rt_synth_pattern(&copied, 0, 32)); XCTAssertNil(rt_synth_pattern(nil, 0, 0))
        var replacement = RTSynthPattern(); replacement.noteCount = 99
        rt_set_synth_pattern(&copied, 2, 0, &replacement)
        rt_set_synth_pattern(&copied, 0, 32, &replacement)
        rack.setSynthPattern(fixed, unit: .tr808, id: PatternID(bank: 0, slot: 0)!)
        XCTAssertEqual(rt_synth_pattern(&rack.storage, 0, 0)?.pointee.hasFreeNotes, 0)
    }

    func testSynthStartAndEndOrderingUseConvertedFloatTimes() throws {
        var p = TB303Pattern.empty()
        p.freeNotes = [
            .init(id: 9, midiNote: 61, startBeat: 0.5, durationBeats: 0.5),
            .init(id: 7, midiNote: 62, startBeat: 0.5 + 1e-9, durationBeats: 0.25),
            .init(id: 2, midiNote: 63, startBeat: 0.25, durationBeats: 0.5),
            .init(id: 4, midiNote: 64, startBeat: 0.5, durationBeats: 0.25, isAccent: true, legatoFromID: 2)
        ]
        let f = try FixedSynthPattern(pattern: p)
        withUnsafeBytes(of: f.storage.notes) { raw in
            let notes = raw.bindMemory(to: RTSynthNote.self)
            XCTAssertEqual(Array(notes.prefix(4)).map(\.noteID), [2, 4, 7, 9])
            XCTAssertEqual(notes[1].legatoFromID, 2); XCTAssertEqual(notes[1].flags, 1)
        }
        withUnsafeBytes(of: f.storage.endOrder) { raw in XCTAssertEqual(Array(raw.prefix(4)), [0, 1, 2, 3]) }
        p.freeNotes = nil
        XCTAssertEqual(try FixedSynthPattern(pattern: p).storage.hasFreeNotes, 0)
        p.freeNotes = []
        XCTAssertEqual(try FixedSynthPattern(pattern: p).storage.hasFreeNotes, 1)
    }

    func testTripletLegacyLoopLinksPublishAtEveryLength() throws {
        let mailbox = EngineMailbox()
        for length in 1...16 {
            var p = TB303Pattern.empty(); p.stepCount = length; p.isTriplet = true
            for i in 0..<length { p.steps[i].isRest = false; p.steps[i].isSlide = true }
            if length > 1 { p.steps[length - 1].isSlide = false; p.steps[length - 1].gateFraction = 0.999 }
            let free = FreeSynthPatternEditing.materialize(p)
            XCTAssertNoThrow(try FreeSynthPatternEditing.validate(free), "length \(length)")
            let fixed = try FixedSynthPattern(pattern: free)
            XCTAssertEqual(fixed.storage.notes.0.legatoFromID, UInt32(length))
            XCTAssertEqual(fixed.storage.notes.0.flags & 3, 2) // accent/previous-loop bits retained
            var steps = FixedPattern(length: length, triplet: true)
            for i in 0..<length {
                steps.setStep(i, midiNote: 36, accent: false, slide: p.steps[i].isSlide, rest: false, gate: p.steps[i].gateFraction)
            }
            var rack = RackPatternSnapshot()
            rack.setPattern(steps, unit: .tb303One, id: PatternID(bank: 0, slot: 0)!)
            rack.setSynthPattern(fixed, unit: .tb303One, id: PatternID(bank: 0, slot: 0)!)
            XCTAssertNotNil(mailbox.publishPatternSnapshot(rack), "length \(length)")
        }
    }

    func testValidSubFloatNotesStayBoundedAndNeverDisappearFromPayload() throws {
        var p = TB303Pattern.empty()
        p.freeNotes = [
            .init(id: 1, midiNote: 60, startBeat: 4.0.nextDown, durationBeats: 4 - 4.0.nextDown),
            .init(id: 2, midiNote: 60, startBeat: 0.137, durationBeats: Double.leastNonzeroMagnitude)
        ]
        let fixed = try FixedSynthPattern(pattern: p)
        XCTAssertEqual(fixed.storage.noteCount, 2)
        XCTAssertGreaterThan(fixed.storage.notes.0.durationBeats, 0)
        XCTAssertLessThan(fixed.storage.notes.1.startBeat, 4)
        XCTAssertLessThanOrEqual(fixed.storage.notes.1.startBeat + fixed.storage.notes.1.durationBeats, 4)
    }

    func testMalformedFreePayloadCannotPublish() throws {
        let mailbox = EngineMailbox(); var rack = RackPatternSnapshot()
        var p = RTSynthPattern(); p.hasFreeNotes = 1; p.noteCount = 129
        rt_set_synth_pattern(&rack.storage, 0, 0, &p)
        XCTAssertNil(mailbox.publishPatternSnapshot(rack))
        p.noteCount = 1 // Zero note ID/duration is also invalid.
        rt_set_synth_pattern(&rack.storage, 0, 0, &p)
        XCTAssertNil(mailbox.publishPatternSnapshot(rack))
    }

    func testMalformedFreePayloadTimesOrderingIDsAndLinksAreRejected() throws {
        let mailbox = EngineMailbox()
        var p = TB303Pattern.empty()
        p.freeNotes = [.init(id: 1, midiNote: 60, startBeat: 0, durationBeats: 0.25),
                       .init(id: 2, midiNote: 60, startBeat: 0.25, durationBeats: 0.25)]
        let valid = try FixedSynthPattern(pattern: p)
        let id = PatternID(bank: 0, slot: 0)!
        for mutation in 0..<17 {
            var bad = valid
            switch mutation {
            case 0:
                bad.storage.notes.0.startBeat = 4; bad.storage.notes.0.durationBeats = .leastNonzeroMagnitude
                bad.storage.notes.1.startBeat = 4; bad.storage.notes.1.durationBeats = .leastNonzeroMagnitude
            case 1: bad.storage.notes.0.startBeat = .nan
            case 2: bad.storage.notes.0.durationBeats = .infinity
            case 3: bad.storage.notes.0.velocity = .nan
            case 4: bad.storage.notes.1.noteID = 1
            case 5: bad.storage.notes.0.legatoFromID = 2; bad.storage.notes.1.legatoFromID = 1
            case 6: bad.storage.notes.0.legatoFromID = 99
            case 7: bad.storage.endOrder.0 = 1; bad.storage.endOrder.1 = 0
            case 8: bad.storage.endOrder.1 = 0
            case 9: bad.storage.notes.0.flags = 4
            case 10: bad.storage.notes.0.reserved = 1
            case 11: bad.storage.notes.0.flags = 2; bad.storage.notes.0.legatoFromID = 2
            case 12: bad.storage.hasFreeNotes = 0
            case 13: bad.storage.hasFreeNotes = 2
            case 14: bad.storage.notes.0.note = 128
            case 15: bad.storage.notes.0.durationBeats = -1
            default:
                bad.storage.notes.0.startBeat = 0.5; bad.storage.endOrder.0 = 1; bad.storage.endOrder.1 = 0
            }
            var rack = RackPatternSnapshot(); rack.setSynthPattern(bad, unit: .tb303One, id: id)
            XCTAssertNil(mailbox.publishPatternSnapshot(&rack), "mutation \(mutation)")
        }
    }

    func testFixedPatternCarriesOptionalEngine() throws {
        let mailbox = EngineMailbox()
        var rack = RackPatternSnapshot()
        let values: [SynthEngineKind?] = [nil, .tb303, .wavetable]
        for (slot, engine) in values.enumerated() {
            var pattern = FixedPattern()
            pattern.engineOverride = engine
            XCTAssertEqual(pattern.engineOverride, engine)
            rack.setPattern(pattern, unit: .tb303One, id: PatternID(bank: 0, slot: slot)!)
        }
        XCTAssertNotNil(mailbox.publishPatternSnapshot(rack))
        let claim = try XCTUnwrap(mailbox.claimSnapshot())
        defer { mailbox.releaseSnapshot(claim.token) }
        var copied = RTRackSnapshot()
        rt_copy_rack(&copied, claim.pointer)
        // A subsequent producer edit cannot change an owned or copied snapshot.
        rack.setPattern(FixedPattern(), unit: .tb303One, id: PatternID(bank: 0, slot: 2)!)
        XCTAssertNotNil(mailbox.publishPatternSnapshot(rack))
        for (slot, raw) in [Int32(-1), 0, 5].enumerated() {
            XCTAssertEqual(rt_pattern_engine(rt_pattern(claim.pointer, 0, UInt32(slot))), raw)
            XCTAssertEqual(rt_pattern_engine(rt_pattern(&copied, 0, UInt32(slot))), raw)
        }
    }

    func testPatternEngineCEncodingAndInvalidValuesAreUnbound() {
        var pattern = RTPattern()
        XCTAssertEqual(rt_pattern_engine(&pattern), -1)
        for raw in Int32(0)...5 {
            rt_set_pattern_engine(&pattern, raw)
            XCTAssertEqual(pattern.synthEngine, UInt32(raw + 1))
            XCTAssertEqual(rt_pattern_engine(&pattern), raw)
        }
        for raw in [Int32(-1), -2, 6, Int32.max] {
            rt_set_pattern_engine(&pattern, raw)
            XCTAssertEqual(pattern.synthEngine, 0)
            XCTAssertEqual(rt_pattern_engine(&pattern), -1)
        }
        for stored in [UInt32(7), UInt32.max] {
            pattern.synthEngine = stored
            XCTAssertEqual(rt_pattern_engine(&pattern), -1)
            var fixed = FixedPattern()
            fixed.storage = pattern
            XCTAssertNil(fixed.engineOverride)
        }
        XCTAssertEqual(rt_pattern_engine(nil), -1)
        rt_set_pattern_engine(nil, 0)
    }

    func testAtomicsAreLockFree() { XCTAssertTrue(EngineMailbox().isLockFree) }
    func testQueueFullFIFOAndWrap() {
        let mailbox = EngineMailbox()
        for cycle in 0..<4 {
            for i in 0..<1024 { XCTAssertTrue(mailbox.trySubmit(.testValue(UInt64(cycle * 1024 + i)))) }
            XCTAssertFalse(mailbox.trySubmit(.testValue(999999)))
            for i in 0..<1024 { XCTAssertEqual(mailbox.pop()?.integer, UInt64(cycle * 1024 + i)) }
            XCTAssertNil(mailbox.pop())
        }
    }
    func testMillionConcurrentTransfers() {
        let mailbox = EngineMailbox()
        let producer = expectation(description: "producer")
        DispatchQueue.global().async {
            for i in 0..<1_000_000 {
                while !mailbox.trySubmit(.testValue(UInt64(i))) { Thread.sleep(forTimeInterval: 0.000001) }
            }
            producer.fulfill()
        }
        for i in 0..<1_000_000 {
            var command: RenderCommand?
            while command == nil { command = mailbox.pop() }
            XCTAssertEqual(command?.integer, UInt64(i))
        }
        wait(for: [producer], timeout: 30)
    }
    func testSnapshotOwnershipAndLatestPublication() {
        let mailbox = EngineMailbox()
        var rack = RackPatternSnapshot()
        rack.setRevision(42, unit: .tb303One, id: PatternID(bank: 3, slot: 7)!)
        let first = mailbox.publishPatternSnapshot(rack)!
        let borrowed = mailbox.claimSnapshot()!
        XCTAssertEqual(first, borrowed.token)
        for i in 0..<100 { rack.revision = UInt64(i); XCTAssertNotNil(mailbox.publishPatternSnapshot(rack)) }
        XCTAssertEqual(rt_pattern_revision(borrowed.pointer, 0, 31), 42)
        mailbox.releaseSnapshot(borrowed.token)
        let next = mailbox.claimSnapshot()!
        XCTAssertEqual(next.pointer.pointee.revision, 99)
        mailbox.releaseSnapshot(next.token)
        XCTAssertNil(mailbox.claimSnapshot())
    }
    func testUrgentStopInvalidatesOldPlayEvenWhenQueueFull() {
        let mailbox = EngineMailbox()
        let old = mailbox.transportGeneration
        for _ in 0..<1024 { XCTAssertTrue(mailbox.trySubmit(.play(generation: old))) }
        let new = mailbox.requestStop()
        XCTAssertGreaterThan(new, old)
        for _ in 0..<1024 { XCTAssertNotEqual(mailbox.pop()?.generation, new) }
        XCTAssertEqual(mailbox.transportGeneration, new)
    }
    func testAllEightSlotsRemainOwnedUntilAcknowledged() {
        let m = EngineMailbox(); let rack = RackPatternSnapshot()
        var tokens: [SnapshotToken] = []
        for _ in 0..<8 { XCTAssertNotNil(m.publishPatternSnapshot(rack)); tokens.append(m.claimSnapshot()!.token) }
        XCTAssertNil(m.publishPatternSnapshot(rack))
        m.releaseSnapshot(tokens[0])
        XCTAssertNotNil(m.publishPatternSnapshot(rack))
        let reused = m.claimSnapshot()!
        m.releaseSnapshot(tokens[0]) // stale acknowledgement cannot free reused storage
        XCTAssertNil(m.publishPatternSnapshot(rack))
        m.releaseSnapshot(reused.token)
        for token in tokens.dropFirst() { m.releaseSnapshot(token) }
        XCTAssertNotNil(m.publishPatternSnapshot(rack))
    }
    func testTelemetryReadsConsistentAtomicFields() {
        let m = EngineMailbox()
        let done = expectation(description: "telemetry")
        DispatchQueue.global().async {
            for i in 1...100_000 {
                var t = RTTelemetry(); t.revision = UInt64(i); t.sampleClock = UInt64(i * 2); t.synthEngineOne = UInt64(i % 6); t.synthEngineTwo = UInt64((i + 2) % 6)
                t.synthLoopDurationOne = Double(i) * 0.5; t.synthLoopDurationTwo = Double(i) * 0.75
                t.synthLoopStartOne = Double(i) * 0.25; t.synthLoopStartTwo = Double(i) * 1.5
                rt_write_telemetry(m.handle, &t)
            }
            done.fulfill()
        }
        for _ in 0..<100_000 {
            var t = RTTelemetry()
            if rt_read_telemetry(m.handle, &t) { XCTAssertEqual(t.sampleClock, t.revision * 2); XCTAssertEqual(t.synthLoopDurationOne, Double(t.revision) * 0.5); XCTAssertEqual(t.synthLoopDurationTwo, Double(t.revision) * 0.75); XCTAssertEqual(t.synthLoopStartOne, Double(t.revision) * 0.25); XCTAssertEqual(t.synthLoopStartTwo, Double(t.revision) * 1.5); XCTAssertEqual(t.synthEngineOne, t.revision % 6); XCTAssertEqual(t.synthEngineTwo, t.revision == 0 ? 0 : (t.revision + 2) % 6) }
        }
        wait(for: [done], timeout: 10)
    }
    func testConcurrentSnapshotPublicationNeverTearsRack() {
        let m = EngineMailbox(); let done = expectation(description: "snapshot producer")
        // RTRackSnapshot is 241,176 bytes. Debug value construction/copies exceed
        // a Dispatch worker's ~544 KiB stack; production host publication is MainActor.
        final class ProducerContext {
            let mailbox: EngineMailbox
            let done: XCTestExpectation
            init(mailbox: EngineMailbox, done: XCTestExpectation) {
                self.mailbox = mailbox
                self.done = done
            }
        }
        let ctx = Unmanaged.passRetained(ProducerContext(mailbox: m, done: done)).toOpaque()
        var attr = pthread_attr_t()
        pthread_attr_init(&attr)
        pthread_attr_setstacksize(&attr, 4 * 1024 * 1024)
        var thread: pthread_t?
        let rc = pthread_create(&thread, &attr, { arg in
            let context = Unmanaged<ProducerContext>.fromOpaque(arg).takeRetainedValue()
            let rackPtr = UnsafeMutablePointer<RackPatternSnapshot>.allocate(capacity: 1)
            rackPtr.initialize(to: RackPatternSnapshot())
            defer { rackPtr.deinitialize(count: 1); rackPtr.deallocate() }
            for revision in 1...10_000 {
                rackPtr.pointee.revision = UInt64(revision)
                for unit in UnitID.allCases { for slot in 0..<32 { rackPtr.pointee.setRevision(UInt64(revision), unit: unit, id: PatternID(bank: slot / 8, slot: slot % 8)!) } }
                while context.mailbox.publishPatternSnapshot(&rackPtr.pointee) == nil { Thread.sleep(forTimeInterval: 0.000001) }
            }
            context.done.fulfill()
            return nil
        }, ctx)
        pthread_attr_destroy(&attr)
        XCTAssertEqual(rc, 0)
        var last: UInt64 = 0
        while last < 10_000 {
            if let claim = m.claimSnapshot() {
                last = claim.pointer.pointee.revision
                for unit in 0..<4 { for slot in 0..<32 { XCTAssertEqual(rt_pattern_revision(claim.pointer, UInt32(unit), UInt32(slot)), last) } }
                m.releaseSnapshot(claim.token)
            }
        }
        wait(for: [done], timeout: 30)
    }
    func testCallbackGateClosePreservesInflightOwnership() {
        let m = EngineMailbox()
        XCTAssertTrue(rt_callback_enter(m.handle)); XCTAssertTrue(rt_callback_enter(m.handle))
        rt_callback_close(m.handle)
        XCTAssertEqual(rt_callback_count(m.handle), 2)
        XCTAssertFalse(rt_callback_enter(m.handle)); XCTAssertEqual(rt_callback_count(m.handle), 2)
        rt_callback_leave(m.handle); rt_callback_leave(m.handle)
        XCTAssertEqual(rt_callback_count(m.handle), 0)
    }
    func testInvalidSnapshotNeverPublishes() {
        let m = EngineMailbox()
        var invalid = RackPatternSnapshot(); invalid.storage.selected.0 = 32
        XCTAssertNil(m.publishPatternSnapshot(invalid)); XCTAssertNil(m.claimSnapshot())
        invalid = RackPatternSnapshot()
        var pattern = FixedPattern(); pattern.storage.length = 0
        invalid.setPattern(pattern, unit: .tr909, id: PatternID(bank: 3, slot: 7)!)
        XCTAssertNil(m.publishPatternSnapshot(invalid))
    }
    func testPatternIDValidation() {
        XCTAssertNil(PatternID(bank: -1, slot: 0))
        XCTAssertNil(PatternID(bank: 4, slot: 0))
        XCTAssertNil(PatternID(bank: 0, slot: 8))
        XCTAssertEqual(PatternID(bank: 3, slot: 7)?.index, 31)
    }
}
