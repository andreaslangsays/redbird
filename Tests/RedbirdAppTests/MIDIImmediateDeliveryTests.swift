import XCTest
import RedbirdCore
@testable import Redbird

@MainActor final class MIDIImmediateDeliveryTests: XCTestCase {
    func testReceivedBatchFlushesRetriedNotesInOrderWithoutTelemetryPolling() throws {
        let suite = "MIDIImmediate.\(UUID().uuidString)"
        let store = SettingsStore(defaults: UserDefaults(suiteName: suite)!)
        store.profile.midi.sourceID = Int32.min // Do not connect a physical source.
        let engine = AudioEngine(startDevice: false, startPolling: false)
        let manager = MIDIManager()
        manager.attach(engine: engine, store: store)
        defer { engine.shutdown(); UserDefaults().removePersistentDomain(forName: suite) }
        let mailbox = engine.controller.mailbox
        while mailbox.pop() != nil {}
        while mailbox.trySubmit(.testValue(0)) {}
        engine.controller.liveNoteOn(unit: 0, note: 60, velocity: 1)
        while mailbox.pop() != nil {}
        manager.receive([.noteOn(channel: 1, note: 64, velocity: 100),
                         .noteOff(channel: 1, note: 64)], overflow: false)
        // The new note pair must follow the older pending note without a UI poll.
        let commands = drain(mailbox)
        XCTAssertEqual(commands.map { $0.storage.kind }, [6, 6, 7])
        XCTAssertEqual(commands.map { $0.integer }, [60, 64, 64])
    }
    func testEmptyBatchAlsoFlushesCoalescedCCWithoutWaitingForTimer() throws {
        let suite = "MIDIImmediateCC.\(UUID().uuidString)"
        let store = SettingsStore(defaults: UserDefaults(suiteName: suite)!)
        store.profile.midi.sourceID = Int32.min
        let engine = AudioEngine(startDevice: false, startPolling: false)
        let manager = MIDIManager()
        manager.attach(engine: engine, store: store)
        defer { engine.shutdown(); UserDefaults().removePersistentDomain(forName: suite) }
        let mailbox = engine.controller.mailbox
        while mailbox.pop() != nil {}
        while mailbox.trySubmit(.testValue(0)) {}
        _ = engine.controller.setParameter(.s1Cutoff, value: 0.1)
        _ = engine.controller.setParameter(.s1Cutoff, value: 0.9)
        while mailbox.pop() != nil {}
        manager.receive([], overflow: false)
        let command = try XCTUnwrap(mailbox.pop())
        XCTAssertEqual(command.storage.parameter, ParameterID.s1Cutoff.rawValue)
        XCTAssertEqual(command.storage.value, 0.9)
        XCTAssertNil(mailbox.pop())
    }
    func testOverflowBatchFlushesPanicInsteadOfPlayingIncomingNotes() {
        let suite = "MIDIImmediateOverflow.\(UUID().uuidString)"
        let store = SettingsStore(defaults: UserDefaults(suiteName: suite)!)
        store.profile.midi.sourceID = Int32.min
        let engine = AudioEngine(startDevice: false, startPolling: false)
        let manager = MIDIManager()
        manager.attach(engine: engine, store: store)
        defer { engine.shutdown(); UserDefaults().removePersistentDomain(forName: suite) }
        let mailbox = engine.controller.mailbox
        while mailbox.pop() != nil {}
        while mailbox.trySubmit(.testValue(0)) {}
        engine.controller.liveNoteOff(unit: 0, note: 60)
        while mailbox.pop() != nil {}
        manager.receive([.noteOn(channel: 1, note: 64, velocity: 100)], overflow: true)
        XCTAssertEqual(drain(mailbox).map { $0.storage.kind }, [7, 8])
        XCTAssertNotNil(manager.error)
    }
    private func drain(_ mailbox: EngineMailbox) -> [RenderCommand] {
        var commands: [RenderCommand] = []
        while let command = mailbox.pop() { commands.append(command) }
        return commands
    }
}
