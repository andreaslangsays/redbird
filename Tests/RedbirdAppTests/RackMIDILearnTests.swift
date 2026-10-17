import XCTest
import AppKit
import RedbirdCore
@testable import Redbird

@MainActor final class RackMIDILearnTests: XCTestCase {
    func testSelectCompleteAndCancelDoNotWriteParameterValues() {
        let learn = RackMIDILearnSession()
        var requested: ParameterID?
        var cancelled = 0
        learn.onSelect = { id, _ in requested = id; return true }
        learn.onCancel = { cancelled += 1 }
        learn.toggle()
        XCTAssertTrue(learn.isActive)
        learn.select(.s1Cutoff)
        XCTAssertEqual(requested, .s1Cutoff)
        XCTAssertEqual(learn.selected, .s1Cutoff)
        learn.completed(address: ParameterID.s1Cutoff.controlAddress!, channel: 1, controller: 74)
        XCTAssertTrue(learn.isActive)
        XCTAssertNil(learn.selected)
        XCTAssertTrue(learn.status.contains("74"))
        learn.cancel()
        XCTAssertFalse(learn.isActive)
        XCTAssertGreaterThan(cancelled, 0)
    }
    func testInactiveUnsupportedAndUnavailableSelectionsCannotArmRouter() {
        let learn = RackMIDILearnSession()
        var requests = 0
        learn.onSelect = { _, _ in requests += 1; return false }
        learn.select(.s1Cutoff)
        XCTAssertEqual(requests, 0)
        learn.toggle()
        learn.select(.s1Engine)
        XCTAssertEqual(requests, 0)
        learn.select(.s1Cutoff)
        XCTAssertEqual(requests, 1)
        XCTAssertNil(learn.selected)
        XCTAssertTrue(learn.isActive)
    }
    func testLiveLearnCompletesPersistsAndCanRetargetWithoutChangingSound() {
        let (engine, store, router, suite) = MIDIRouterTests().makeRig()
        defer { engine.shutdown(); UserDefaults().removePersistentDomain(forName: suite) }
        let learn = RackMIDILearnSession()
        router.onChange = {
            if router.learningAddress == nil, learn.selected != nil { learn.cancel() }
        }
        router.onLearned = { learn.completed(address: $0, channel: $1, controller: $2) }
        learn.onCancel = { router.cancelLearn() }
        learn.onSelect = { id, mode in
            if let unit = MIDIConfiguration.parameterUnit(id.controlAddress!) { store.selectMIDITarget(unit) }
            router.beginLearn(address: id.controlAddress!, mode: mode)
            return router.learningAddress == id.controlAddress
        }
        let original = engine.synth2State.cutoff
        learn.toggle(); learn.select(.s1Cutoff); learn.select(.s2Cutoff)
        XCTAssertTrue(learn.isActive)
        XCTAssertEqual(store.profile.midi.noteTarget, 1)
        XCTAssertEqual(engine.synth2State.cutoff, original)
        router.receive(.controlChange(channel: 1, controller: 74, value: 127))
        XCTAssertTrue(learn.isActive)
        XCTAssertNil(learn.selected)
        XCTAssertEqual(engine.synth2State.cutoff, original, "Learning must not move the sound parameter")
        XCTAssertEqual(store.profile.midi.mappings.last?.parameterAddress, ParameterID.s2Cutoff.controlAddress)
        let restored = SettingsStore(defaults: UserDefaults(suiteName: suite)!)
        XCTAssertEqual(restored.profile.midi.mappings, store.profile.midi.mappings)
        router.receive(.controlChange(channel: 1, controller: 74, value: 0))
        XCTAssertEqual(engine.synth2State.cutoff, 0)
        learn.select(.d8Volume); learn.cancel()
        router.receive(.controlChange(channel: 1, controller: 7, value: 80))
        XCTAssertFalse(store.profile.midi.mappings.contains { $0.controller == 7 })
    }

    func testShortcutIgnoresRepeatPreservesTextSelectionAndEscapeCancels() {
        let learn = RackMIDILearnSession()
        func press(_ key: UInt16, _ text: String?, _ flags: NSEvent.ModifierFlags,
                   repeatKey: Bool = false, editing: Bool = false) -> Bool {
            RackMIDILearnShortcut.handle(keyCode: key, characters: text, modifiers: flags,
                                        isRepeat: repeatKey, isEditingText: editing, learn: learn)
        }
        XCTAssertFalse(press(0, "a", .command, editing: true))
        XCTAssertFalse(learn.isActive)
        XCTAssertTrue(press(0, "A", [.command, .capsLock]))
        XCTAssertTrue(learn.isActive)
        XCTAssertTrue(press(0, "a", .command, repeatKey: true))
        XCTAssertTrue(learn.isActive)
        XCTAssertTrue(press(53, nil, []))
        XCTAssertFalse(learn.isActive)
        XCTAssertFalse(press(53, nil, []))
        XCTAssertFalse(press(0, "a", [.command, .shift]))
    }

}
