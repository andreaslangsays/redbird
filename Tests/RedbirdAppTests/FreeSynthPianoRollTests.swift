import XCTest
import Combine
import SwiftUI
import AppKit
import RedbirdCore
@testable import Redbird

@MainActor final class FreeSynthPianoRollTests: XCTestCase {
    func testMountingFreeRollAtRackWidthDoesNotAuthorNotes() throws {
        let state = TB303State(unitId: 1)
        state.engineKind = .junoDCO
        state.setPatternMode(.free)
        let original = state.currentPattern
        let roll = FreeSynthPianoRoll(state: state, playback: PlaybackIndicator(), audition: { _ in })
        let view = NSHostingView(rootView: roll)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1072, height: RackDesignLayout.pianoHeight), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = view
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        view.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: URL(fileURLWithPath: "/tmp/redbird-piano-roll.png"))
        XCTAssertEqual(state.currentPattern, original)
    }

    func testNativeRollDrawingSelectionVelocityAndProtectedDeletion() throws {
        let state = TB303State(unitId: 1)
        state.engineKind = .junoDCO
        state.currentPattern = TB303Pattern(stepCount: 16, freeNotes: [])
        state.snap = .off
        let host = NSHostingView(rootView: FreeSynthPianoRoll(state: state, playback: PlaybackIndicator(), audition: { _ in }))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1072, height: RackDesignLayout.pianoHeight), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        func refresh() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)); host.layoutSubtreeIfNeeded() }
        func inputs(_ view: NSView) -> [PianoRollInputView] {
            (view as? PianoRollInputView).map { [$0] } ?? view.subviews.flatMap(inputs)
        }
        refresh()
        let surface = try XCTUnwrap(inputs(host).first)
        func mouse(_ type: NSEvent.EventType, _ point: CGPoint, modifiers: NSEvent.ModifierFlags = []) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: surface.convert(point, to: nil), modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }
        let start = CGPoint(x: 200, y: 675), end = CGPoint(x: 300, y: 675)
        surface.mouseDown(with: mouse(.leftMouseDown, start))
        surface.mouseDragged(with: mouse(.leftMouseDragged, end))
        XCTAssertEqual(state.currentPattern.freeNotes, [], "Drawing only previews until release")
        surface.mouseUp(with: mouse(.leftMouseUp, end))
        let drawn = try XCTUnwrap(state.currentPattern.freeNotes?.first)
        XCTAssertEqual(drawn.durationBeats, 100.0 / 62 * 0.25, accuracy: 0.0001)
        refresh()
        // Click selects the existing note without deleting it.
        let body = CGPoint(x: 210, y: 675)
        surface.mouseDown(with: mouse(.leftMouseDown, body))
        surface.mouseUp(with: mouse(.leftMouseUp, body))
        XCTAssertEqual(state.currentPattern.freeNotes?.count, 1)
        refresh()
        surface.mouseDown(with: mouse(.leftMouseDown, body, modifiers: .option))
        surface.mouseUp(with: mouse(.leftMouseUp, CGPoint(x: 210, y: 695), modifiers: .option))
        let quieter = try XCTUnwrap(state.currentPattern.freeNotes?.first)
        XCTAssertLessThan(quieter.velocity, drawn.velocity)
        XCTAssertEqual(quieter.startBeat, drawn.startBeat)
        refresh()
        let deletion = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "\u{7f}", charactersIgnoringModifiers: "\u{7f}", isARepeat: false, keyCode: 51)!
        XCTAssertTrue(surface.performKeyEquivalent(with: deletion))
        XCTAssertEqual(state.currentPattern.freeNotes, [])
    }

    func testLiveMIDIRecordingWritesFreeNotesAndDrumSteps() throws {
        let rig = MIDIRecordingRig(); defer { rig.cleanup() }
        rig.start(); rig.render(4410); rig.on(); rig.render(11025); rig.off()
        let note = try XCTUnwrap(rig.engine.synth1State.currentPattern.freeNotes?.first)
        XCTAssertEqual(note.startBeat, 0.2, accuracy: 0.0001)
        XCTAssertEqual(note.durationBeats, 0.5, accuracy: 0.0001)
        for unit in [2, 3] {
            _ = rig.store.selectMIDITarget(unit)
            let step = try XCTUnwrap(rig.engine.synthScopeSource.telemetry).unitPositions[unit].step
            rig.on(36, velocity: 120)
            if unit == 2 {
                XCTAssertTrue(rig.engine.tr808State.currentPattern.steps[1][step])
                XCTAssertTrue(rig.engine.tr808State.currentPattern.steps[0][step])
            } else { XCTAssertEqual(rig.engine.tr909State.currentPattern.steps[1][step], 2) }
        }
        _ = rig.store.selectMIDITarget(1)
        rig.engine.synth2State.engineKind = .tb303
        let step = try XCTUnwrap(rig.engine.synthScopeSource.telemetry).unitPositions[1].step
        rig.on(90, velocity: 120)
        XCTAssertEqual(rig.engine.synth2State.currentPattern.steps[step].midiNoteNumber, 60)
        XCTAssertTrue(rig.engine.synth2State.currentPattern.steps[step].isAccent)
        XCTAssertFalse(rig.engine.synth2State.currentPattern.steps[step].isRest)
    }

    func testFreeChordMoveResizeDeleteUsesStableIDs() throws {
        let state = TB303State(unitId: 1)
        state.engineKind = .junoDCO
        let originalSteps = state.currentPattern.steps
        state.clearCurrentPattern()
        XCTAssertEqual(state.currentPattern.freeNotes, [])
        XCTAssertEqual(state.currentPattern.steps, originalSteps)

        let chordPitches: [UInt8] = [60, 64, 67, 71, 74]
        var createdIDs: [UInt32] = []
        for pitch in chordPitches {
            let note = try XCTUnwrap(state.insertFreeNote(midiNote: pitch, startBeat: 0.137, durationBeats: 0.611))
            createdIDs.append(note.id)
        }
        XCTAssertEqual(Set(createdIDs).count, 5)
        let notesAfterInsert = try XCTUnwrap(state.currentPattern.freeNotes)
        XCTAssertEqual(notesAfterInsert.count, 5)
        for (index, pitch) in chordPitches.enumerated() {
            XCTAssertEqual(notesAfterInsert[index].id, createdIDs[index])
            XCTAssertEqual(notesAfterInsert[index].midiNote, pitch)
            XCTAssertEqual(notesAfterInsert[index].startBeat, 0.137)
            XCTAssertEqual(notesAfterInsert[index].durationBeats, 0.611)
        }

        // Move one chord note in time and pitch; ID and remaining chord notes stay untouched.
        let movedID = createdIDs[2]
        let moved = try XCTUnwrap(state.moveFreeNote(id: movedID, startBeat: 0.413, midiNote: 69))
        XCTAssertEqual(moved.id, movedID)
        XCTAssertEqual(moved.startBeat, 0.413)
        XCTAssertEqual(moved.midiNote, 69)
        XCTAssertEqual(moved.durationBeats, 0.611)

        // Resize across step boundary while keeping ID and clamping at pattern end if needed.
        let resized = try XCTUnwrap(state.resizeFreeNote(id: movedID, durationBeats: 1.173))
        XCTAssertEqual(resized.id, movedID)
        XCTAssertEqual(resized.startBeat, 0.413)
        XCTAssertEqual(resized.durationBeats, 1.173)

        // Moving near loop end clips right edge to pattern duration (4.0 beats).
        let clipped = try XCTUnwrap(state.moveFreeNote(id: movedID, startBeat: 3.5, midiNote: 69))
        XCTAssertEqual(clipped.id, movedID)
        XCTAssertEqual(clipped.startBeat, 3.5)
        XCTAssertEqual(clipped.durationBeats, 0.5, accuracy: 1e-9)

        // Delete only the selected note; the other 4 chord notes remain with their IDs.
        XCTAssertTrue(state.deleteFreeNote(id: movedID))
        let remaining = try XCTUnwrap(state.currentPattern.freeNotes)
        XCTAssertEqual(remaining.map(\.id), [createdIDs[0], createdIDs[1], createdIDs[3], createdIDs[4]])
        for note in remaining {
            XCTAssertEqual(note.startBeat, 0.137)
            XCTAssertEqual(note.durationBeats, 0.611)
        }

        // Legato link cleanup: moving or deleting a predecessor only clears affected links.
        var slidePattern = TB303Pattern(stepCount: 4, engineOverride: .mini3)
        for i in 0..<4 {
            slidePattern.steps[i] = TB303Step(stepIndex: i, note: i * 2, octave: 0, isAccent: false, isSlide: true, isRest: false)
        }
        state.currentPattern = FreeSynthPatternEditing.materialize(slidePattern)
        XCTAssertEqual(state.currentPattern.freeNotes?.first(where: { $0.id == 2 })?.legatoFromID, 1)
        XCTAssertEqual(state.currentPattern.freeNotes?.first(where: { $0.id == 3 })?.legatoFromID, 2)
        XCTAssertEqual(state.currentPattern.freeNotes?.first(where: { $0.id == 4 })?.legatoFromID, 3)
        _ = state.moveFreeNote(id: 2, startBeat: 0.35, midiNote: 38)
        XCTAssertNil(state.currentPattern.freeNotes?.first(where: { $0.id == 2 })?.legatoFromID)
        XCTAssertNil(state.currentPattern.freeNotes?.first(where: { $0.id == 3 })?.legatoFromID)
        XCTAssertEqual(state.currentPattern.freeNotes?.first(where: { $0.id == 4 })?.legatoFromID, 3)
        XCTAssertNoThrow(try FreeSynthPatternEditing.validate(state.currentPattern))
    }

    func testSnapDoesNotRewriteExistingNotes() throws {
        let state = TB303State(unitId: 1)
        state.engineKind = .supersaw
        XCTAssertEqual(state.snap, .off)
        state.clearCurrentPattern()

        let note = SynthNoteEvent(id: 1, midiNote: 60, startBeat: 0.137, durationBeats: 0.611)
        XCTAssertEqual(FreeSynthRollInteraction.quantizedBeat(note.startBeat, snap: .off, triplet: false), 0.137)
        XCTAssertEqual(FreeSynthRollInteraction.quantizedBeat(note.startBeat, snap: .sixteenth, triplet: false), 0.25)

        let inserted = try XCTUnwrap(state.insertFreeNote(midiNote: 60, startBeat: 0.137, durationBeats: 0.611))
        XCTAssertEqual(inserted.startBeat, 0.137)
        XCTAssertEqual(inserted.durationBeats, 0.611)

        // Toggling snap through all modes must never rewrite existing notes.
        for snap in SynthSnap.allCases {
            state.snap = snap
            let current = try XCTUnwrap(state.currentPattern.freeNotes?.first)
            XCTAssertEqual(current.startBeat, 0.137)
            XCTAssertEqual(current.durationBeats, 0.611)
        }

        // Verify all snap grid sizes for straight and triplet patterns.
        XCTAssertNil(SynthSnap.off.stepBeats(triplet: false))
        XCTAssertEqual(SynthSnap.quarter.stepBeats(triplet: false)!, 1.0, accuracy: 1e-12)
        XCTAssertEqual(SynthSnap.eighth.stepBeats(triplet: false)!, 0.5, accuracy: 1e-12)
        XCTAssertEqual(SynthSnap.sixteenth.stepBeats(triplet: false)!, 0.25, accuracy: 1e-12)
        XCTAssertEqual(SynthSnap.thirtySecond.stepBeats(triplet: false)!, 0.125, accuracy: 1e-12)

        XCTAssertEqual(SynthSnap.quarter.stepBeats(triplet: true)!, 2.0 / 3.0, accuracy: 1e-12)
        XCTAssertEqual(SynthSnap.eighth.stepBeats(triplet: true)!, 1.0 / 3.0, accuracy: 1e-12)
        XCTAssertEqual(SynthSnap.sixteenth.stepBeats(triplet: true)!, 1.0 / 6.0, accuracy: 1e-12)
        XCTAssertEqual(SynthSnap.thirtySecond.stepBeats(triplet: true)!, 1.0 / 12.0, accuracy: 1e-12)

        // Zoom and coordinate conversion do not alter stored note data.
        for zoom: CGFloat in [1.0, 1.5, 2.0] {
            let x = FreeSynthRollInteraction.xPosition(forBeat: inserted.startBeat, columnWidth: 62 * zoom, stepBeats: 0.25)
            let roundTripBeat = FreeSynthRollInteraction.beat(atX: x, columnWidth: 62 * zoom, stepBeats: 0.25)
            XCTAssertEqual(roundTripBeat, inserted.startBeat, accuracy: 1e-12)
            XCTAssertEqual(state.currentPattern.freeNotes?.first?.startBeat, 0.137)
        }

        // Ordinary poly patterns can exceed the old 128-note boundary.
        state.snap = .off
        state.currentPattern.freeNotes = (1...129).map { id in
            SynthNoteEvent(id: UInt32(id), midiNote: UInt8(36 + id % 48), startBeat: 0.2, durationBeats: 0.1)
        }
        XCTAssertNotNil(state.insertFreeNote(midiNote: 72, startBeat: 3.8, durationBeats: 0.1))
        XCTAssertEqual(state.currentPattern.freeNotes?.count, 130)
        XCTAssertFalse(FreeSynthRollInteraction.isAtCapacity(state.currentPattern))
        state.currentPattern.freeNotes = (1...131072).map { id in
            SynthNoteEvent(id: UInt32(id), midiNote: 60, startBeat: 0.2, durationBeats: 0.1)
        }
        XCTAssertTrue(FreeSynthRollInteraction.isAtCapacity(state.currentPattern))
        XCTAssertNotNil(FreeSynthRollInteraction.statusMessage(for: state.currentPattern, editingEngine: state.editingEngineKind, supportsFreeNotes: true))
        XCTAssertNil(state.insertFreeNote(midiNote: 72, startBeat: 3.8, durationBeats: 0.1))
        XCTAssertEqual(state.currentPattern.freeNotes?.count, 131072)
    }

    func testMountedEditorFollowsSelectedEngineAndBackend() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        let state = engine.synth1State
        let originalSteps = state.currentPattern.steps

        let root = RackSynthPanel(engine: engine, state: state, playback: engine.playbackIndicators[0], initiallyExpanded: true)
            .environmentObject(RackMIDILearnSession())
        let view = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 420), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = view; window.orderFront(nil)
        defer { window.orderOut(nil) }

        func snapshot() throws -> Data {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            view.layoutSubtreeIfNeeded()
            let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: rep)
            return Data(bytes: try XCTUnwrap(rep.bitmapData), count: rep.bytesPerRow * rep.pixelsHigh)
        }

        // Starts on TB-303 step editor without materializing free notes.
        let tb303Pixels = try snapshot()
        XCTAssertEqual(state.editingEngineKind, .tb303)
        XCTAssertNil(state.currentPattern.freeNotes)

        // Switching track engine to Juno DCO switches mounted editor to FreeSynthPianoRoll without materializing freeNotes.
        state.engineKind = .junoDCO
        let junoPixels = try snapshot()
        XCTAssertNotEqual(junoPixels, tb303Pixels)
        XCTAssertEqual(state.editingEngineKind, .junoDCO)
        XCTAssertNil(state.currentPattern.freeNotes)
        XCTAssertEqual(state.currentPattern.steps, originalSteps)

        // While another pattern is playing on TB-303, the editor still follows the edited pattern's target engine.
        state.updateSynthPlayback(engine: .tb303, pattern: 1)
        XCTAssertEqual(state.editingEngineKind, .junoDCO)

        // Setting pattern override to TB-303 switches the mounted editor back to 303 step editor.
        state.currentPattern.engineOverride = .tb303
        let override303Pixels = try snapshot()
        XCTAssertEqual(state.editingEngineKind, .tb303)
        XCTAssertNotEqual(override303Pixels, junoPixels)

        // Switching pattern override to FM 2 and then switching backend to nativeReference updates the mounted view.
        state.currentPattern.engineOverride = .fm2
        let fm2DirectPixels = try snapshot()
        try engine.selectBackend(.nativeReference)
        XCTAssertFalse(engine.soundEngineBackend.supportsFreeSynthNotes)
        let fm2ReferencePixels = try snapshot()
        XCTAssertNotEqual(fm2ReferencePixels, fm2DirectPixels, "Mounted editor must display unsupported backend notice")
        XCTAssertNil(state.currentPattern.freeNotes, "Opening or switching backend/engine must never materialize freeNotes")

        // Exercise the wider free-length toolbar at the rack's standard editor width.
        state.setPatternMode(.free)
        _ = try snapshot()
        let toolbarBitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: toolbarBitmap)
        let toolbarPNG = try XCTUnwrap(toolbarBitmap.representation(using: .png, properties: [:]))
        try toolbarPNG.write(to: URL(fileURLWithPath: "/tmp/redbird-piano-roll-toolbar.png"))
    }

    func testFreePlayheadDoesNotInvalidateRack() {
        let state = TB303State(unitId: 1)
        state.engineKind = .mini3
        let playback = PlaybackIndicator()
        let panelObserver = RackPresentationObserver.bass(state)
        let legacyPlayhead = LegacyPlaybackObserver(playback)
        let freePlayhead = FreePlaybackObserver(playback)

        var panelChanges = 0
        var legacyChanges = 0
        var freeChanges = 0
        let t1 = panelObserver.objectWillChange.sink { panelChanges += 1 }
        let t2 = legacyPlayhead.objectWillChange.sink { legacyChanges += 1 }
        let t3 = freePlayhead.objectWillChange.sink { freeChanges += 1 }

        playback.update(position: .init(step: 0, pattern: 0), playing: true, beatPosition: 0)
        let initialPanel = panelChanges
        let initialLegacy = legacyChanges
        let initialFree = freeChanges

        for i in 1...200 {
            let v = Float(i) / 200
            state.cutoff = v; state.resonance = v; state.attack = v; state.release = v
            state.sustain = v; state.shape = v; state.spread = v; state.motion = v
            playback.update(position: .init(step: 0, pattern: 0), playing: true, beatPosition: Double(i) * 0.001)
        }

        XCTAssertEqual(panelChanges, initialPanel, "Fine playhead and 200 knob updates must not invalidate the rack panel")
        XCTAssertEqual(legacyChanges, initialLegacy, "Fine beatPosition updates within the same step must not invalidate legacy step observers")
        XCTAssertEqual(freeChanges - initialFree, 200, "Free playhead observer receives fine beat updates")
        withExtendedLifetime([t1, t2, t3]) {}
    }
}
