import XCTest
import RedbirdCore
import RealtimeSupport
@testable import Redbird

@MainActor final class MIDIPatternTriggerTests: XCTestCase {
    private func rig(target: String = "activeUnit", channel: Int = 10, base: Int = 36,
                     unit: Int = 0, mainChannel: Int = 1) throws -> (AudioEngine, SettingsStore, MIDIControllerRouter, String) {
        let suite = "MIDIPatternTrigger.\(UUID().uuidString)"
        let store = SettingsStore(defaults: UserDefaults(suiteName: suite)!)
        store.profile.midi = try configuration(target: target, channel: channel, base: base, unit: unit)
        store.profile.midiChannel = mainChannel
        let engine = AudioEngine(startDevice: false, startPolling: false)
        let router = MIDIControllerRouter(engine: engine, store: store)
        while engine.controller.mailbox.pop() != nil {}
        return (engine, store, router, suite)
    }
    private func configuration(target: String, channel: Int, base: Int, unit: Int) throws -> MIDIConfiguration {
        let data = try JSONSerialization.data(withJSONObject: ["patternTriggerTarget": target,
            "patternTriggerChannel": channel, "patternTriggerBaseNote": base, "noteTarget": unit])
        return try JSONDecoder().decode(MIDIConfiguration.self, from: data)
    }
    private func selections(_ engine: AudioEngine) -> [Int] {
        [engine.synth1State.activePatternIndex, engine.synth2State.activePatternIndex,
         engine.tr808State.activePatternIndex, engine.tr909State.activePatternIndex]
    }
    private func commands(_ engine: AudioEngine) -> [RenderCommand] {
        var result: [RenderCommand] = []
        while let command = engine.controller.mailbox.pop() { result.append(command) }
        return result
    }
    func testDedicatedPadChannelChoosesActivePatternAndBankWithoutSoundingNotes() throws {
        let (engine, _, router, suite) = try rig()
        defer { engine.shutdown(); UserDefaults().removePersistentDomain(forName: suite) }
        engine.synth1State.selectedBank = 2
        router.receive(.noteOn(channel: 10, note: 43, velocity: 100))
        XCTAssertEqual(selections(engine), [23, 0, 0, 0])
        router.receive(.noteOn(channel: 10, note: 45, velocity: 100))
        XCTAssertEqual(selections(engine), [15, 0, 0, 0])
        router.receive(.noteOff(channel: 10, note: 45))
        XCTAssertNil(router.currentNote)
        XCTAssertTrue(commands(engine).isEmpty)
        let snapshot = try XCTUnwrap(engine.controller.mailbox.claimSnapshot())
        defer { engine.controller.mailbox.releaseSnapshot(snapshot.token) }
        XCTAssertEqual(rt_selected(snapshot.pointer, 0), 15)
    }
    func testAllUnitsLaunchInOneSnapshotAndKeepUnchangedBankOrSlot() throws {
        let (engine, _, router, suite) = try rig(target: "allUnits")
        defer { engine.shutdown(); UserDefaults().removePersistentDomain(forName: suite) }
        engine.synth1State.selectedPatternInBank = 1
        engine.synth2State.selectedPatternInBank = 2
        engine.tr808State.selectedPatternInBank = 3
        engine.tr909State.selectedPatternInBank = 4
        let before = try XCTUnwrap(engine.controller.mailbox.claimSnapshot())
        let revision = before.pointer.pointee.revision
        engine.controller.mailbox.releaseSnapshot(before.token)
        router.receive(.noteOn(channel: 10, note: 47, velocity: 100)) // Bank D
        XCTAssertEqual(selections(engine), [25, 26, 27, 28])
        let bank = try XCTUnwrap(engine.controller.mailbox.claimSnapshot())
        XCTAssertEqual(bank.pointer.pointee.revision, revision + 1, "Publish the four requests together")
        for unit: UInt32 in 0..<4 { XCTAssertEqual(rt_selected(bank.pointer, unit), 25 + unit) }
        engine.controller.mailbox.releaseSnapshot(bank.token)
        router.receive(.noteOn(channel: 10, note: 36, velocity: 100))
        XCTAssertEqual(selections(engine), [24, 24, 24, 24])
        XCTAssertTrue(commands(engine).isEmpty)
    }
    func testTriggerChannelDoesNotAdmitUnrelatedCCOrNotes() throws {
        let (engine, _, router, suite) = try rig()
        defer { engine.shutdown(); UserDefaults().removePersistentDomain(forName: suite) }
        router.beginLearn(address: 0x1001, mode: .absolute)
        router.receive(.controlChange(channel: 10, controller: 74, value: 127))
        XCTAssertEqual(router.learningAddress, 0x1001)
        router.receive(.noteOn(channel: 10, note: 60, velocity: 100))
        router.receive(.noteOn(channel: 2, note: 39, velocity: 100))
        XCTAssertEqual(selections(engine), [0, 0, 0, 0])
        XCTAssertNil(router.currentNote)
        XCTAssertTrue(commands(engine).isEmpty)
        router.receive(.noteOn(channel: 1, note: 60, velocity: 100))
        router.receive(.noteOn(channel: 10, note: 39, velocity: 100))
        router.receive(.noteOff(channel: 10, note: 39))
        XCTAssertEqual(router.currentNote, 60)
        router.receive(.noteOff(channel: 1, note: 60))
        XCTAssertEqual(commands(engine).map { $0.storage.kind }, [6, 7])
    }
    func testFollowMainChannelAndOffModeKeepTheirExistingNoteRouting() throws {
        let (engine, store, router, suite) = try rig(channel: 0)
        defer { engine.shutdown(); UserDefaults().removePersistentDomain(forName: suite) }
        router.receive(.noteOn(channel: 10, note: 40, velocity: 100))
        XCTAssertEqual(engine.synth1State.selectedPatternInBank, 0)
        router.receive(.noteOn(channel: 1, note: 40, velocity: 100))
        XCTAssertEqual(engine.synth1State.selectedPatternInBank, 4)
        XCTAssertTrue(commands(engine).isEmpty)
        store.profile.midi = try configuration(target: "off", channel: 10, base: 36, unit: 0)
        _ = commands(engine)
        router.receive(.noteOn(channel: 1, note: 40, velocity: 100))
        XCTAssertEqual(router.currentNote, 40)
        XCTAssertEqual(commands(engine).map { $0.storage.kind }, [6])
    }
    func testEveryActiveUnitAndHighestValidPadRange() throws {
        for targetUnit in 0..<4 {
            let (engine, _, router, suite) = try rig(base: 116, unit: targetUnit)
            defer { engine.shutdown(); UserDefaults().removePersistentDomain(forName: suite) }
            router.receive(.noteOn(channel: 10, note: 123, velocity: 127))
            router.receive(.noteOn(channel: 10, note: 127, velocity: 127))
            var expected = [0, 0, 0, 0]; expected[targetUnit] = 31
            XCTAssertEqual(selections(engine), expected)
            router.receive(.noteOn(channel: 10, note: 116, velocity: 0))
            router.receive(.noteOn(channel: 10, note: 116, velocity: 128))
            XCTAssertEqual(selections(engine), expected)
            XCTAssertTrue(commands(engine).isEmpty)
        }
    }
    func testChangingTriggerConfigurationClearsHeldAndSustainedNotes() throws {
        let (engine, store, router, suite) = try rig(target: "off")
        defer { engine.shutdown(); UserDefaults().removePersistentDomain(forName: suite) }
        router.receive(.noteOn(channel: 1, note: 60, velocity: 100))
        router.receive(.controlChange(channel: 1, controller: 64, value: 127))
        router.receive(.noteOff(channel: 1, note: 60))
        _ = commands(engine)
        store.profile.midi = try configuration(target: "activeUnit", channel: 1, base: 56, unit: 0)
        XCTAssertNil(router.currentNote)
        XCTAssertEqual(commands(engine).map { $0.storage.kind }, [8])
        router.receive(.noteOff(channel: 1, note: 60))
        XCTAssertTrue(commands(engine).isEmpty)
        XCTAssertEqual(engine.synth1State.selectedPatternInBank, 0)
    }
    func testRunningRackAppliesPadSelectionAtExistingLoopBoundaries() throws {
        let (engine, _, router, suite) = try rig(target: "allUnits")
        defer { engine.shutdown(); UserDefaults().removePersistentDomain(forName: suite) }
        engine.clock.bpm = 240
        engine.synth1State.currentPattern.stepCount = 2
        engine.synth2State.currentPattern.stepCount = 2
        engine.tr808State.currentPattern.stepCount = 2
        engine.tr909State.currentPattern.stepCount = 2
        engine.startPlayback()
        func render(_ count: Int) {
            var left = [Float](repeating: 0, count: count), right = left
            engine.renderOffline(frameCount: count, left: &left, right: &right)
            XCTAssertTrue(left.allSatisfy(\.isFinite))
        }
        render(64)
        XCTAssertEqual(engine.synthScopeSource.telemetry?.unitPositions.map(\.pattern), [0, 0, 0, 0])
        router.receive(.noteOn(channel: 10, note: 37, velocity: 100))
        XCTAssertEqual(selections(engine), [1, 1, 1, 1])
        render(1000)
        XCTAssertEqual(engine.synthScopeSource.telemetry?.unitPositions.map(\.pattern), [0, 0, 0, 0],
                       "Pad selection must not cut the running pattern short")
        render(10000)
        XCTAssertEqual(engine.synthScopeSource.telemetry?.unitPositions.map(\.pattern), [1, 1, 1, 1])
    }

    func testAllUnitSelectionRetainsLatestCoherentRequestUnderSnapshotBackpressure() throws {
        let (engine, _, router, suite) = try rig(target: "allUnits")
        let mailbox = engine.controller.mailbox
        var tokens: [SnapshotToken] = []
        defer {
            for token in tokens { mailbox.releaseSnapshot(token) }
            engine.shutdown(); UserDefaults().removePersistentDomain(forName: suite)
        }
        for slot in 0..<8 {
            engine.synth1State.selectedPatternInBank = slot
            tokens.append(try XCTUnwrap(mailbox.claimSnapshot()).token)
        }
        router.receive(.noteOn(channel: 10, note: 46, velocity: 100))
        router.receive(.noteOn(channel: 10, note: 43, velocity: 100))
        XCTAssertNil(mailbox.claimSnapshot())
        mailbox.releaseSnapshot(tokens.removeFirst())
        router.flushImmediate()
        let snapshot = try XCTUnwrap(mailbox.claimSnapshot())
        defer { mailbox.releaseSnapshot(snapshot.token) }
        for unit: UInt32 in 0..<4 { XCTAssertEqual(rt_selected(snapshot.pointer, unit), 23) }
        XCTAssertTrue(commands(engine).isEmpty)
    }

}
