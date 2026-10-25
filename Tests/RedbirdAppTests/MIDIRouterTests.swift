import XCTest
import RedbirdCore
@testable import Redbird

@MainActor final class MIDIRouterTests: XCTestCase {
    func makeRig() -> (AudioEngine, SettingsStore, MIDIControllerRouter, String) {
        let suite = "MIDITests.\(UUID().uuidString)"
        let store = SettingsStore(defaults: UserDefaults(suiteName: suite)!)
        let engine = AudioEngine(startDevice: false, startPolling: false)
        let router = MIDIControllerRouter(engine: engine, store: store)
        return (engine, store, router, suite)
    }
    func testCustomPCFLearnPersistsAndRoutesIndependentControls() throws {
        let (engine, store, router, suite) = makeRig()
        defer { engine.shutdown(); UserDefaults().removePersistentDomain(forName: suite) }
        let classicFrequency = engine.fxState.pcfFreq
        for (id, cc) in [(ParameterID.customPcfFrequency, UInt8(74)), (.customPcfSmoothing, UInt8(71))] {
            let address = try XCTUnwrap(id.controlAddress)
            router.beginLearn(address: address, mode: .absolute)
            XCTAssertEqual(router.learningAddress, address)
            router.receive(.controlChange(channel: 1, controller: cc, value: 64))
            XCTAssertTrue(store.profile.isValid)
            router.receive(.controlChange(channel: 1, controller: cc, value: 127))
            XCTAssertEqual(engine.fxState.pcfConfiguration.parameterValue(id), 1)
            router.receive(.controlChange(channel: 1, controller: cc, value: 0))
            XCTAssertEqual(engine.fxState.pcfConfiguration.parameterValue(id), 0)
        }
        XCTAssertEqual(engine.fxState.pcfFreq, classicFrequency)
        XCTAssertEqual(store.profile.midi.mappings.count, 2)
    }
    func testLearnPersistsAndCCUpdatesVisibleModelUnderRangeLimits() throws {
        let (engine, store, router, suite) = makeRig()
        defer { engine.shutdown(); UserDefaults().removePersistentDomain(forName: suite) }
        var profile = store.profile
        profile.bassRanges[1] = .init(minimum: 0.2, maximum: 0.7)
        store.profile = profile; engine.applySettings(profile)
        router.beginLearn(address: 0x1001, mode: .absolute)
        router.receive(.controlChange(channel: 1, controller: 74, value: 127))
        XCTAssertEqual(store.profile.midi.mappings.first?.controller, 74)
        XCTAssertNil(router.learningAddress)
        router.receive(.controlChange(channel: 1, controller: 74, value: 127))
        XCTAssertEqual(engine.synth1State.cutoff, 0.7)
        store.profile.midiChannel = 2
        router.receive(.controlChange(channel: 1, controller: 74, value: 0))
        XCTAssertEqual(engine.synth1State.cutoff, 0.7)
    }
    func testNewSynthParameterLearnFollowsTarget() {
        let (engine,store,router,suite)=makeRig()
        defer { engine.shutdown();UserDefaults().removePersistentDomain(forName:suite) }
        engine.synth1State.engineKind = .wavetable
        router.beginLearn(address:0x7104,mode:.absolute)
        router.receive(.controlChange(channel:1,controller:71,value:64))
        XCTAssertTrue(store.profile.isValid)
        router.receive(.controlChange(channel:1,controller:71,value:127))
        XCTAssertEqual(engine.synth1State.shape,1)
        store.selectMIDITarget(1)
        router.receive(.controlChange(channel:1,controller:71,value:0))
        XCTAssertEqual(engine.synth1State.shape,1)
    }
    func testHeldNotesLastPrioritySustainAndReturnToPreviousNote() {
        let (engine, _, router, suite) = makeRig()
        defer { engine.shutdown(); UserDefaults().removePersistentDomain(forName: suite) }
        router.receive(.noteOn(channel: 1, note: 60, velocity: 100))
        router.receive(.noteOn(channel: 1, note: 64, velocity: 80))
        XCTAssertEqual(router.currentNote, 64)
        router.receive(.noteOff(channel: 1, note: 64))
        XCTAssertEqual(router.currentNote, 60)
        router.receive(.controlChange(channel: 1, controller: 64, value: 127))
        router.receive(.noteOff(channel: 1, note: 60))
        XCTAssertEqual(router.currentNote, 60)
        router.receive(.controlChange(channel: 1, controller: 64, value: 0))
        XCTAssertNil(router.currentNote)
        router.receive(.noteOn(channel: 1, note: 67, velocity: 100))
        router.panic(); XCTAssertNil(router.currentNote)
    }
    func testRewindAndBackpressureResetHeldNotesAndTransportTogether() {
        let (engine, _, router, suite) = makeRig()
        defer { engine.shutdown(); UserDefaults().removePersistentDomain(forName: suite) }
        router.receive(.noteOn(channel: 1, note: 60, velocity: 100))
        engine.rewind(); XCTAssertNil(router.currentNote)
        engine.startPlayback()
        var filled = 0
        while engine.controller.mailbox.trySubmit(.testValue(42)), filled < 20000 { filled += 1 }
        for i in 0..<257 {
            router.receive(.noteOn(channel: 1, note: UInt8(i % 2 == 0 ? 60 : 64), velocity: 100))
            if !engine.clock.isPlaying { break }
        }
        XCTAssertFalse(engine.clock.isPlaying)
        XCTAssertNil(router.currentNote)
        router.receive(.noteOff(channel: 1, note: 64))
        XCTAssertNil(router.currentNote)
    }
    func testRackRadioTargetIsExclusivePersistentAndClearsHeldNote() {
        let (engine, store, router, suite) = makeRig()
        defer { engine.shutdown(); UserDefaults().removePersistentDomain(forName: suite) }
        router.receive(.noteOn(channel: 1, note: 60, velocity: 100))
        router.beginLearn(address: 0x1001, mode: .absolute)
        XCTAssertTrue(store.selectMIDITarget(2))
        XCTAssertNil(router.learningAddress)
        XCTAssertEqual(store.profile.midi.noteTarget, 2)
        XCTAssertNil(router.currentNote)
        XCTAssertEqual(SettingsStore(defaults: UserDefaults(suiteName: suite)!).profile.midi.noteTarget, 2)
        store.profile.midi.enabled = false
        XCTAssertFalse(store.selectMIDITarget(1))
        XCTAssertEqual(store.profile.midi.noteTarget, 2)
        XCTAssertFalse(store.selectMIDITarget(7))
    }
    func testControllerBanksFollowRadioTargetAndKeepOtherInstrumentUnchanged() {
        let (engine, store, router, suite) = makeRig()
        defer { engine.shutdown(); UserDefaults().removePersistentDomain(forName: suite) }
        router.beginLearn(address: 0x1001, mode: .absolute)
        router.receive(.controlChange(channel: 1, controller: 74, value: 64))
        store.selectMIDITarget(1)
        router.beginLearn(address: 0x2001, mode: .absolute)
        router.receive(.controlChange(channel: 1, controller: 74, value: 64))
        XCTAssertEqual(store.profile.midi.mappings.count, 2)
        router.receive(.controlChange(channel: 1, controller: 74, value: 127))
        XCTAssertEqual(engine.synth1State.cutoff, 0.5)
        XCTAssertEqual(engine.synth2State.cutoff, 1)
        store.selectMIDITarget(0)
        router.receive(.controlChange(channel: 1, controller: 74, value: 0))
        XCTAssertEqual(engine.synth1State.cutoff, 0)
        XCTAssertEqual(engine.synth2State.cutoff, 1)
    }
    func testArturiaRelativeLearnUsesCurrentParameterInsteadOfJump() {
        let (engine, _, router, suite) = makeRig()
        defer { engine.shutdown(); UserDefaults().removePersistentDomain(forName: suite) }
        router.beginLearn(address: 0x1001, mode: .relative1)
        router.receive(.controlChange(channel: 1, controller: 71, value: 65))
        XCTAssertEqual(engine.synth1State.cutoff, 0.5)
        router.receive(.controlChange(channel: 1, controller: 71, value: 65))
        XCTAssertEqual(engine.synth1State.cutoff, 0.5 + 1.0/127, accuracy: 0.00001)
    }
}
