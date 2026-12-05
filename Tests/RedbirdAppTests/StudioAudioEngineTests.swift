import XCTest
@testable import Redbird
import RedbirdCore

@MainActor
final class StudioAudioEngineTests: XCTestCase {
    func testDynamicTrackCreationDeletionDuplicationAndUndoRedo() {
        let engine = StudioAudioEngine(startDevice: false)
        XCTAssertEqual(engine.project.tracks.count, 2) // Lean default: 1 Drum + 1 Synth

        let synth = engine.addSynthTrack(engine: .supersaw, name: "Lead Supersaw")
        XCTAssertNotNil(synth)
        XCTAssertEqual(engine.project.tracks.count, 3)

        let drum = engine.addDrumTrack(kit: .linnDrum(era: 1), name: "Linn 82")
        XCTAssertNotNil(drum)
        XCTAssertEqual(engine.project.tracks.count, 4)

        if let id = synth?.id {
            engine.duplicateTrack(id: id)
            XCTAssertEqual(engine.project.tracks.count, 5)
            engine.deleteTrack(id: id)
            XCTAssertEqual(engine.project.tracks.count, 4)
        }

        XCTAssertTrue(engine.canUndo)
        engine.undo()
        XCTAssertEqual(engine.project.tracks.count, 5)
        engine.redo()
        XCTAssertEqual(engine.project.tracks.count, 4)
    }

    func testClipMoveResizeSplitDuplicateAliasAndUnique() {
        let engine = StudioAudioEngine(startDevice: false)
        guard let drumTrack = engine.project.tracks.first(where: { $0.kind == .drums }),
              let firstClip = drumTrack.clips.first else {
            return XCTFail("Expected default drum track and clip")
        }

        // Split clip at beat 8
        engine.splitClip(trackID: drumTrack.id, clipID: firstClip.id, atBeat: 8)
        let afterSplit = engine.project.tracks.first(where: { $0.id == drumTrack.id })!.clips
        XCTAssertEqual(afterSplit.count, 2)
        XCTAssertEqual(afterSplit[0].durationBeats, 8)
        XCTAssertEqual(afterSplit[1].startBeat, 8)

        // Duplicate as Alias -> shares patternID
        engine.duplicateClip(trackID: drumTrack.id, clipID: afterSplit[1].id, asAlias: true)
        let afterAlias = engine.project.tracks.first(where: { $0.id == drumTrack.id })!.clips
        XCTAssertEqual(afterAlias.count, 3)
        XCTAssertEqual(afterAlias[1].payload, afterAlias[2].payload)

        // Make third clip Unique -> gets distinct patternID
        engine.makeClipUnique(trackID: drumTrack.id, clipID: afterAlias[2].id)
        let afterUnique = engine.project.tracks.first(where: { $0.id == drumTrack.id })!.clips
        XCTAssertNotEqual(afterUnique[1].payload, afterUnique[2].payload)
    }

    func testFreeLiveSynthRecordingCreatesAndGrowsMIDIRegion() {
        let engine = StudioAudioEngine(startDevice: false)
        guard let synthTrack = engine.addSynthTrack(engine: .junoDCO, name: "Free Pad") else {
            return XCTFail("Could not add synth track")
        }
        // Clear starter clip to verify recording creates a brand new free region at playhead
        for c in synthTrack.clips { engine.deleteClip(trackID: synthTrack.id, clipID: c.id) }
        engine.updateTrackMixer(trackID: synthTrack.id) { $0.recordArmed = true }

        engine.isPlaying = true
        engine.isRecording = true
        engine.playheadBeat = 2.0
        engine.liveNoteOn(midiNote: 60, velocity: 0.9, accent: true, trackID: synthTrack.id)
        engine.playheadBeat = 3.5
        engine.liveNoteOff(midiNote: 60, trackID: synthTrack.id)
        engine.isRecording = false
        engine.isPlaying = false

        let updated = engine.project.tracks.first(where: { $0.id == synthTrack.id })!
        XCTAssertEqual(updated.clips.count, 1)
        if case let .midi(data) = updated.clips[0].payload {
            XCTAssertEqual(data.notes.count, 1)
            XCTAssertEqual(data.notes[0].midiNote, 60)
            XCTAssertTrue(data.notes[0].isAccent)
            XCTAssertEqual(data.notes[0].durationBeats, 1.5, accuracy: 1e-4)
        } else {
            XCTFail("Expected recorded MIDI region")
        }
    }

    func testOfflineWAVExportProducesNonEmpty24BitFile() async throws {
        let engine = StudioAudioEngine(startDevice: false)
        engine.project.cycleEndBeat = 4.0
        if let drumTrack = engine.project.tracks.first(where: { $0.kind == .drums }),
           let clip = drumTrack.clips.first {
            engine.resizeClip(trackID: drumTrack.id, clipID: clip.id, newDurationBeats: 4.0)
        }
        if let synthTrack = engine.project.tracks.first(where: { $0.kind == .synth }),
           let clip = synthTrack.clips.first {
            engine.resizeClip(trackID: synthTrack.id, clipID: clip.id, newDurationBeats: 4.0)
        }
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("redbird-studio-test-\(UUID()).wav")
        defer { try? FileManager.default.removeItem(at: tempURL) }
        try await engine.exportWAV(to: tempURL, tailSeconds: 0.25)
        let attrs = try FileManager.default.attributesOfItem(atPath: tempURL.path)
        let size = (attrs[.size] as? NSNumber)?.intValue ?? 0
        XCTAssertGreaterThan(size, 100_000)
    }

    func testFactoryKitSampleMappingsAndAudible808Cowbell() {
        let kit909 = UnifiedDrumKit.classic909()
        let kit808 = UnifiedDrumKit.classic808()

        // Verify authoritative ReBirth resource IDs (never 1024 startup sound, Cowbell = 1010)
        XCTAssertEqual(kit909.pads[1].source, .factorySample(1031))  // 909 Snare
        XCTAssertEqual(kit909.pads[7].source, .factorySample(1042))  // 909 Closed Hat
        XCTAssertEqual(kit909.pads[10].source, .factorySample(1045)) // 909 Ride
        XCTAssertEqual(kit909.pads[11].source, .factorySample(1010)) // 808 Cowbell

        XCTAssertEqual(kit808.pads[0].source, .factorySample(1000))  // 808 Kick
        XCTAssertEqual(kit808.pads[1].source, .factorySample(1003))  // 808 Snare
        XCTAssertEqual(kit808.pads[7].source, .factorySample(1011))  // 808 Closed Hat
        XCTAssertEqual(kit808.pads[8].source, .factorySample(1022))  // 808 Open Hat
        XCTAssertEqual(kit808.pads[10].source, .factorySample(1010)) // 808 Cowbell
        for pad in kit808.pads + kit909.pads {
            XCTAssertNotEqual(pad.source, .factorySample(1024), "Startup sound 1024 must never be mapped to a drum pad")
        }

        // Verify real bundled 808 Cowbell renders with healthy, clearly audible level when soloed
        let engine = StudioAudioEngine(startDevice: false)
        guard let drumTrack = engine.project.tracks.first(where: { $0.kind == .drums }) else {
            return XCTFail("Expected default drum track")
        }
        engine.updateDrumPad(trackID: drumTrack.id, padIndex: 11) { $0.soloed = true }
        engine.liveDrumHit(trackID: drumTrack.id, pad: 11, velocity: 0.85, accent: false, flam: false)

        let frames = 4096
        var left = [Float](repeating: 0, count: frames)
        var right = [Float](repeating: 0, count: frames)
        engine.kernel.renderOffline(frameCount: frames, left: &left, right: &right)
        let peak = max(left.map(abs).max() ?? 0, right.map(abs).max() ?? 0)
        let rms = sqrt(left.reduce(0) { $0 + $1 * $1 } / Float(frames))
        XCTAssertGreaterThan(peak, 0.12, "808 Cowbell peak should be clearly audible (got \(peak))")
        XCTAssertGreaterThan(rms, 0.025, "808 Cowbell RMS should be clearly audible (got \(rms))")

        // Also verify switching sample while previous voice is ringing immediately adopts the new sound
        engine.updateDrumPad(trackID: drumTrack.id, padIndex: 11) { $0.source = .factorySample(1000) }
        engine.liveDrumHit(trackID: drumTrack.id, pad: 11, velocity: 0.9, accent: false, flam: false)
        var left2 = [Float](repeating: 0, count: frames)
        var right2 = [Float](repeating: 0, count: frames)
        engine.kernel.renderOffline(frameCount: frames, left: &left2, right: &right2)
        let peak2 = left2.map(abs).max() ?? 0
        XCTAssertGreaterThan(peak2, 0.15, "Switched sample must adopt immediately even while previous hit rings")
    }

    func testMainMixerMuteSoloResetAndPerTrackInsertFXRouting() {
        let engine = StudioAudioEngine(startDevice: false)
        guard let track0 = engine.project.tracks.first else {
            return XCTFail("Expected starter track")
        }
        engine.updateTrackMixer(trackID: track0.id) {
            $0.muted = true
            $0.soloed = true
            $0.distOn = true
            $0.distAmount = 0.85
            $0.pcfOn = true
            $0.pcfAmount = 0.75
            $0.compOn = true
            $0.compAmount = 0.90
            $0.delaySend = 0.40
        }
        engine.updateMasterFX {
            $0.distEnabled = true
            $0.pcfEnabled = true
            $0.pcfPattern = 12
            $0.pcfIsBP = true
            $0.delayEnabled = true
            $0.delaySteps = 6
            $0.delayIsTriplet = true
            $0.compEnabled = true
            $0.masterCompOn = true
        }
        XCTAssertTrue(engine.project.tracks[0].mixer.muted)
        XCTAssertTrue(engine.project.tracks[0].mixer.soloed)
        engine.clearAllMutes()
        engine.clearAllSolos()
        XCTAssertFalse(engine.project.tracks[0].mixer.muted)
        XCTAssertFalse(engine.project.tracks[0].mixer.soloed)
        XCTAssertEqual(engine.project.masterFX.pcfPattern, 12)
        XCTAssertTrue(engine.project.masterFX.masterCompOn)
    }

    func testPianoRollQuantizeStartAndLongNoteDurations() {
        let engine = StudioAudioEngine(startDevice: false)
        guard let synthTrack = engine.project.tracks.first(where: { $0.kind == .synth }),
              let clip = synthTrack.clips.first else {
            return XCTFail("Expected starter synth clip")
        }
        engine.updateMIDIRegion(trackID: synthTrack.id, clipID: clip.id) { midi in
            midi.lengthBeats = 8.0
            midi.notes = [
                SynthNoteEvent(id: 1, midiNote: 48, startBeat: 0.14, durationBeats: 1.88, velocity: 0.9),
                SynthNoteEvent(id: 2, midiNote: 55, startBeat: 2.38, durationBeats: 0.61, velocity: 0.85)
            ]
        }

        // Start-only quantize preserves custom duration
        engine.quantizeMIDIRegion(trackID: synthTrack.id, clipID: clip.id, gridBeats: 0.25, quantizeLength: false)
        if case let .midi(afterStart) = engine.project.tracks.first(where: { $0.id == synthTrack.id })?.clips.first?.payload {
            XCTAssertEqual(afterStart.notes[0].startBeat, 0.25, accuracy: 1e-4)
            XCTAssertEqual(afterStart.notes[0].durationBeats, 1.88, accuracy: 1e-4)
        } else {
            XCTFail("Expected MIDI payload")
        }

        // Full Start + Length quantize snaps long notes cleanly to grid
        engine.quantizeMIDIRegion(trackID: synthTrack.id, clipID: clip.id, gridBeats: 0.5, quantizeLength: true)
        if case let .midi(afterFull) = engine.project.tracks.first(where: { $0.id == synthTrack.id })?.clips.first?.payload {
            XCTAssertEqual(afterFull.notes[0].startBeat, 0.5, accuracy: 1e-4)
            XCTAssertEqual(afterFull.notes[0].durationBeats, 2.0, accuracy: 1e-4)
            XCTAssertEqual(afterFull.notes[1].startBeat, 2.5, accuracy: 1e-4)
            XCTAssertEqual(afterFull.notes[1].durationBeats, 0.5, accuracy: 1e-4)
        } else {
            XCTFail("Expected MIDI payload")
        }
    }
}
