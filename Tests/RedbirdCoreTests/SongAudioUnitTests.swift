import XCTest
import AVFoundation
import AudioToolbox
import RealtimeSupport
@testable import RedbirdCore

final class SongAudioUnitTests: XCTestCase {
    private func unit() throws -> RackAudioUnit {
        let au = try RackAudioUnit(componentDescription: RackAudioUnit.componentDescription)
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        au.sampleURLs = Dictionary(uniqueKeysWithValues: (1000...1045).map { ($0, root.appendingPathComponent("Sources/Assets/Audio/\($0)")) })
        return au
    }
    private func arrangement() -> SongArrangement {
        SongArrangement(tracks: [[.init(id: 17, pattern: 7, startBeat: 8, durationBeats: 16)], [], [], []], mode: .song)
    }
    func testSongSetterPublishesCoherentArrangementAndRejectsInvalidEdit() throws {
        let au = try unit()
        XCTAssertTrue(au.setSongArrangement(arrangement()))
        XCTAssertEqual(au.currentSong().arrangement, arrangement())
        XCTAssertEqual(au.currentSong().version, 6)
        var token: UInt64 = 0
        let rack = try XCTUnwrap(rt_claim_snapshot(au.kernel.mailbox.handle, &token))
        XCTAssertEqual(rack.pointee.song.enabled, 1)
        XCTAssertEqual(rt_song_block(rack, 0, 0).id, 17)
        XCTAssertGreaterThan(rack.pointee.song.revision, 0)
        rt_release_snapshot(au.kernel.mailbox.handle, token)
        var invalid = arrangement()
        invalid.tracks[0][0].id = 0
        XCTAssertFalse(au.setSongArrangement(invalid))
        XCTAssertEqual(au.currentSong().arrangement, arrangement())
    }
    func testSongStateRoundTripAndFreshEditorRackKeepArrangement() throws {
        let first = try unit(), second = try unit()
        XCTAssertTrue(first.setSongArrangement(arrangement()))
        second.fullState = first.fullState
        XCTAssertNil(second.stateError)
        XCTAssertEqual(second.currentSong().arrangement, arrangement())
        let data = try XCTUnwrap(second.fullStateForDocument?["rackSong"] as? Data)
        XCTAssertEqual(try RackDocumentCodec.decodeSong(data).version, 6)
        var rack = RackPatternSnapshot()
        XCTAssertTrue(second.publishEditorRack(&rack))
        var token: UInt64 = 0
        let published = try XCTUnwrap(rt_claim_snapshot(second.kernel.mailbox.handle, &token))
        defer { rt_release_snapshot(second.kernel.mailbox.handle, token) }
        XCTAssertEqual(rt_song_block(published, 0, 0).id, 17)
        XCTAssertEqual(published.pointee.song.enabled, 1)
    }
    func testReplacingSamplesRepublishesArrangementAndSourcePatterns() throws {
        let au = try unit()
        var document = au.currentSong()
        document.patterns303One[7].steps[0].note = 7
        document.patterns303One[7].steps[0].isRest = false
        au.updateSongDocument(document)
        XCTAssertTrue(au.setSongArrangement(arrangement()))
        // Consume the earlier pending publication. Replacement must publish a
        // fresh complete rack for the newly prepared kernel to adopt.
        var token: UInt64 = 0
        _ = try XCTUnwrap(rt_claim_snapshot(au.kernel.mailbox.handle, &token))
        rt_release_snapshot(au.kernel.mailbox.handle, token)
        try au.replaceSamples(RenderKernelTests.samples())
        token = 0
        let rack = try XCTUnwrap(rt_claim_snapshot(au.kernel.mailbox.handle, &token))
        defer { rt_release_snapshot(au.kernel.mailbox.handle, token) }
        XCTAssertEqual(rack.pointee.song.enabled, 1)
        XCTAssertEqual(rt_song_block(rack, 0, 0).id, 17)
        let pattern = try XCTUnwrap(rt_pattern(rack, 0, 7))
        XCTAssertEqual(rt_step(pattern, 0).flags & 4, 0)
        XCTAssertEqual(rt_step(pattern, 0).note, 43)
    }
    func testContinuousHostLoopRestartsSongAfterNaturalEnd() throws {
        let au = try unit()
        var document = au.currentSong()
        document.patterns303One[7].steps[0].isRest = false
        au.updateSongDocument(document)
        let shortSong = SongArrangement(tracks: [[.init(id: 91, pattern: 7, startBeat: 0, durationBeats: 0.05)], [], [], []], mode: .song)
        XCTAssertTrue(au.setSongArrangement(shortSong))
        var beat = 0.0
        au.transportStateBlock = { flags, _, _, _ in flags?.pointee = .moving; return true }
        au.musicalContextBlock = { tempo, _, _, currentBeat, _, _ in
            tempo?.pointee = 120; currentBeat?.pointee = beat; return true
        }
        try au.allocateRenderResources()
        defer { au.deallocateRenderResources() }
        let helper = AudioUnitRenderTests()
        for index in 0..<5 {
            beat = Double(index * 256) / 22050
            _ = helper.render(au, sampleTime: Double(index * 256))
        }
        XCTAssertEqual(au.kernel.telemetry?.isPlaying, false)
        XCTAssertEqual(au.kernel.telemetry?.songPositionBeat ?? -1, 0.05, accuracy: 0.00001)
        // A host loop changes the musical beat while render sample timestamps
        // remain continuous and the host transport remains moving.
        beat = 0
        let audio = helper.render(au, sampleTime: 1280)
        XCTAssertEqual(au.kernel.telemetry?.isPlaying, true)
        XCTAssertEqual(au.kernel.telemetry?.songPositionBeat ?? -1, 256.0 / 22050, accuracy: 0.00001)
        XCTAssertGreaterThan(audio.map(abs).max() ?? 0, 0.0001)
    }
    func testHostNonzeroBeatStartAndSeekSelectSourcePatternWithoutRewindingEachCallback() throws {
        let au = try unit()
        var moving = true
        var beat = 9.0
        au.transportStateBlock = { flags, _, _, _ in flags?.pointee = moving ? .moving : []; return true }
        au.musicalContextBlock = { tempo, _, _, currentBeat, _, _ in tempo?.pointee = 120; currentBeat?.pointee = beat; return true }
        XCTAssertTrue(au.setSongArrangement(arrangement()))
        try au.allocateRenderResources()
        defer { au.deallocateRenderResources() }
        let helper = AudioUnitRenderTests()
        _ = helper.render(au, sampleTime: 0)
        XCTAssertEqual(au.kernel.telemetry?.unitPositions[0].pattern, 7)
        XCTAssertEqual(au.kernel.telemetry?.unitPositions[0].step, 4)
        // A continuous callback advances from the existing timeline even when the
        // host supplies a stale beat. These callbacks cross the next step.
        for index in 1...24 { _ = helper.render(au, sampleTime: Double(index * 256)) }
        XCTAssertEqual(au.kernel.telemetry?.unitPositions[0].step, 5)
        beat = 10
        _ = helper.render(au, sampleTime: 100000)
        XCTAssertEqual(au.kernel.telemetry?.unitPositions[0].step, 8)
        moving = false
        _ = helper.render(au, sampleTime: 100256)
        XCTAssertEqual(au.kernel.telemetry?.isPlaying, false)
    }
}
