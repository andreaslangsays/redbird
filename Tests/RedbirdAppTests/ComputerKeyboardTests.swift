import XCTest
import AppKit
import RedbirdCore
@testable import Redbird

@MainActor final class ComputerKeyboardTests: XCTestCase {
    func testAlwaysAvailableWithoutHardwareAndKeyUpUsesCapturedPitch() {
        let rig=MIDIRecordingRig(); defer { rig.cleanup() }
        rig.store.profile.midi.enabled=false
        let keyboard=ComputerKeyboardController(router:rig.router,store:rig.store)
        XCTAssertFalse(rig.store.profile.midi.enabled)
        XCTAssertTrue(keyboard.keyDown(code:0,characters:"a"))
        XCTAssertEqual(rig.router.currentNote,36)
        XCTAssertTrue(keyboard.keyDown(code:0,characters:"q",isRepeat:true))
        XCTAssertEqual(keyboard.heldKeyCount,1)
        XCTAssertTrue(keyboard.keyUp(code:0))
        XCTAssertNil(rig.router.currentNote)
    }
    func testChordReleaseKeepsOtherComputerAndHardwareOwners() {
        let rig=MIDIRecordingRig(); defer { rig.cleanup() }
        rig.store.profile.midi.enabled=true
        let keyboard=ComputerKeyboardController(router:rig.router,store:rig.store)
        rig.on(36)
        _=keyboard.keyDown(code:0,characters:"a")
        _=keyboard.keyDown(code:1,characters:"s")
        XCTAssertEqual(keyboard.heldKeyCount,2)
        _=keyboard.keyUp(code:1); _=keyboard.keyUp(code:0)
        XCTAssertEqual(rig.router.currentNote,36,"Physical keyboard still owns its held note")
        rig.off(36); XCTAssertNil(rig.router.currentNote)
    }
    func testTargetOctavePanicAndTypingCancelOwnedKeysWithoutStaleReleases() {
        let rig=MIDIRecordingRig(); defer { rig.cleanup() }
        let keyboard=ComputerKeyboardController(router:rig.router,store:rig.store)
        _=keyboard.keyDown(code:0,characters:"a")
        rig.store.profile.midi.noteTarget=1
        XCTAssertEqual(keyboard.heldKeyCount,0); XCTAssertNil(rig.router.currentNote)
        _=keyboard.keyDown(code:1,characters:"s")
        XCTAssertEqual(rig.router.currentNote,50)
        XCTAssertFalse(keyboard.keyUp(code:0)); XCTAssertEqual(rig.router.currentNote,50)
        keyboard.changeOctave(unit:1,delta:1)
        XCTAssertEqual(keyboard.heldKeyCount,0); XCTAssertNil(rig.router.currentNote)
        XCTAssertEqual(rig.store.profile.computerKeyboardOctaves,[2,4])
        _=keyboard.keyDown(code:0,characters:"a")
        XCTAssertFalse(keyboard.keyDown(code:2,characters:"d",isEditingText:true))
        XCTAssertEqual(keyboard.heldKeyCount,0)
        _=keyboard.keyDown(code:0,characters:"a")
        rig.router.panic(); XCTAssertEqual(keyboard.heldKeyCount,0)
        XCTAssertFalse(keyboard.keyDown(code:0,characters:"a",isRepeat:true))
        XCTAssertNil(rig.router.currentNote)
    }
    func testShortcutsAndNonMusicalKeysPassThroughAndOctavesAreBounded() {
        let rig=MIDIRecordingRig(); defer { rig.cleanup() }
        let keyboard=ComputerKeyboardController(router:rig.router,store:rig.store)
        for modifiers: NSEvent.ModifierFlags in [.command,.option,.control] {
            XCTAssertFalse(keyboard.keyDown(code:0,characters:"a",modifiers:modifiers))
        }
        for key in [" ","q","1"] { XCTAssertFalse(keyboard.keyDown(code:0,characters:key)) }
        XCTAssertTrue(keyboard.keyDown(code:7,characters:"x"))
        XCTAssertEqual(rig.store.profile.computerKeyboardOctaves,[3,3])
        keyboard.changeOctave(unit:0,delta:100); XCTAssertEqual(rig.store.profile.computerKeyboardOctaves[0],8)
        keyboard.changeOctave(unit:0,delta:-100); XCTAssertEqual(rig.store.profile.computerKeyboardOctaves[0],1)
    }
    func testComputerKeysRecordNotesWithoutStartingExternalMIDIOrPatternPads() throws {
        let rig=MIDIRecordingRig(); defer { rig.cleanup() }
        rig.store.profile.midi.enabled=false
        rig.store.profile.midi.patternTriggerTarget = .allUnits
        rig.store.profile.midi.patternTriggerBaseNote=36
        let keyboard=ComputerKeyboardController(router:rig.router,store:rig.store)
        rig.start(); rig.render(128)
        _=keyboard.keyDown(code:0,characters:"a");rig.render(4096);_=keyboard.keyUp(code:0);rig.render(128)
        let notes=try XCTUnwrap(rig.engine.synth1State.currentPattern.freeNotes)
        XCTAssertEqual(notes.count,1)
        let recorded=try XCTUnwrap(notes.first)
        XCTAssertEqual(recorded.midiNote,36)
        XCTAssertGreaterThan(recorded.durationBeats,0)
        XCTAssertEqual(rig.engine.synth1State.activePatternIndex,0)
    }
    func testThreeSimultaneousKeysMatchHardwareChordInTheSameAudioBlock() {
        let computer=MIDIRecordingRig(), physical=MIDIRecordingRig()
        defer { computer.cleanup();physical.cleanup() }
        computer.store.profile.midi.enabled=false
        // Give both rigs the same idle reset state before measuring input latency.
        for rig in [computer,physical] { rig.router.panic();rig.render(64) }
        let keyboard=ComputerKeyboardController(router:computer.router,store:computer.store)
        for (code,key,note): (UInt16,String,UInt8) in [(0,"a",36),(2,"d",40),(5,"g",43)] {
            _=keyboard.keyDown(code:code,characters:key)
            physical.on(note,velocity:100)
        }
        XCTAssertEqual(keyboard.heldKeyCount,3)
        var l=[Float](repeating:0,count:512),r=l,expected=l,expectedR=l
        computer.engine.renderOffline(frameCount:512,left:&l,right:&r)
        physical.engine.renderOffline(frameCount:512,left:&expected,right:&expectedR)
        XCTAssertEqual(l,expected);XCTAssertEqual(r,expectedR)
        XCTAssertGreaterThan(l.map(abs).max() ?? 0,0)
        _=keyboard.keyUp(code:2);physical.off(40)
        computer.engine.renderOffline(frameCount:512,left:&l,right:&r)
        physical.engine.renderOffline(frameCount:512,left:&expected,right:&expectedR)
        XCTAssertEqual(l,expected);XCTAssertEqual(r,expectedR)
        XCTAssertEqual(keyboard.heldKeyCount,2)
    }
    func test303ReturnsToHeldComputerThenHardwareNote() {
        let rig=MIDIRecordingRig(); defer { rig.cleanup() }
        rig.engine.synth1State.engineKind = .tb303
        let keyboard=ComputerKeyboardController(router:rig.router,store:rig.store)
        rig.on(48)
        _=keyboard.keyDown(code:0,characters:"a")
        _=keyboard.keyDown(code:2,characters:"d")
        XCTAssertEqual(rig.router.currentNote,40)
        _=keyboard.keyUp(code:2)
        XCTAssertEqual(rig.router.currentNote,36)
        _=keyboard.keyUp(code:0)
        XCTAssertEqual(rig.router.currentNote,48)
        rig.off(48)
        XCTAssertNil(rig.router.currentNote)
    }
    func testSynthTwoModernVoiceLevelCanBeUnmutedWithoutChangingKeyboardRouting() {
        for kind in SynthEngineKind.allCases where kind != .tb303 {
            let rig=MIDIRecordingRig();defer {rig.cleanup()}
            rig.store.profile.midi.enabled=false;rig.store.profile.midi.noteTarget=1
            rig.engine.synth2State.engineKind=kind
            rig.engine.synth2State.accent=0
            let keyboard=ComputerKeyboardController(router:rig.router,store:rig.store)
            rig.render(128)
            func peak() -> Float {
                var left=[Float](repeating:0,count:4096),right=left
                rig.engine.renderOffline(frameCount:4096,left:&left,right:&right)
                return max(left.map(abs).max() ?? 0,right.map(abs).max() ?? 0)
            }
            _=keyboard.keyDown(code:0,characters:"a")
            XCTAssertEqual(rig.router.currentNote,48)
            XCTAssertEqual(peak(),0,"LEVEL0 intentionally silences modern engines")
            _=keyboard.keyUp(code:0)
            rig.engine.synth2State.accent=0.5
            _=keyboard.keyDown(code:0,characters:"a")
            XCTAssertGreaterThan(peak(),0.0001,"Restoring LEVEL must restore computer-key playback for \(kind)")
            _=keyboard.keyUp(code:0)
        }
    }
    func testSynthTwoComputerNotesReachEveryEngineStoppedAndPlaying() {
        for kind in SynthEngineKind.allCases {
            for playing in [false,true] {
                let rig=MIDIRecordingRig();defer { rig.cleanup() }
                rig.store.profile.midi.enabled=false
                rig.engine.synth2State.engineKind=kind
                var pattern=TB303Pattern.empty();pattern.engineOverride=kind
                rig.engine.synth2State.currentPattern=pattern
                let keyboard=ComputerKeyboardController(router:rig.router,store:rig.store)
                rig.store.selectMIDITarget(1,allowComputerKeyboard:true)
                if playing { rig.start(record:false) }
                rig.render(128)
                XCTAssertTrue(keyboard.keyDown(code:0,characters:"a"))
                var left=[Float](repeating:0,count:4096),right=left
                rig.engine.renderOffline(frameCount:4096,left:&left,right:&right)
                let peak=max(left.map(abs).max() ?? 0,right.map(abs).max() ?? 0)
                XCTAssertGreaterThan(peak,0.0001,"Synth2 \(kind), playing \(playing)")
                _=keyboard.keyUp(code:0)
            }
        }
    }
    func testDrumsRemainFixedAcrossHardwareLayoutAndSynthOctaves() {
        for unit in [2,3] {
            let rig=MIDIRecordingRig(); defer { rig.cleanup() }
            rig.store.profile.midi.noteTarget=unit
            rig.store.profile.midi.drumLayout = .gm
            rig.store.profile.computerKeyboardOctaves=[8,1]
            let keyboard=ComputerKeyboardController(router:rig.router,store:rig.store)
            rig.start();rig.render(128)
            for (code,key) in Array("asdfghjklöä").enumerated() {
                XCTAssertTrue(keyboard.keyDown(code:UInt16(code),characters:String(key)))
                _=keyboard.keyUp(code:UInt16(code))
            }
            XCTAssertFalse(keyboard.keyDown(code:13,characters:"w"))
            XCTAssertFalse(keyboard.keyDown(code:7,characters:"x"))
            XCTAssertEqual(rig.store.profile.computerKeyboardOctaves,[8,1])
            if unit==2 {
                for instrument in 1...11 { XCTAssertTrue(rig.engine.tr808State.currentPattern.steps[instrument][0]) }
            } else {
                for instrument in 1...11 { XCTAssertGreaterThan(rig.engine.tr909State.currentPattern.steps[instrument][0],0) }
            }
        }
    }
}
