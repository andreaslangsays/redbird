import XCTest
import RealtimeSupport
@testable import RedbirdCore

final class SongArrangementTests: XCTestCase {
    private func block(_ id: UInt32 = 1, pattern: Int = 0, start: Double = 0, duration: Double = 4) -> SongBlock {
        SongBlock(id: id, pattern: pattern, startBeat: start, durationBeats: duration)
    }
    private func song(_ blocks: [SongBlock], mode: SongPlaybackMode = .song) -> SongArrangement {
        SongArrangement(tracks: [blocks, [], [], []], mode: mode, loop: true)
    }
    private func document() -> RackSongDocument {
        RackSongDocument(title: "Arrangement", patterns303One: Array(repeating: .empty(), count: 32), patterns303Two: Array(repeating: .empty(), count: 32), patterns808: Array(repeating: TR808Pattern(), count: 32), patterns909: Array(repeating: TR909Pattern(), count: 32), selections: [0, 0, 0, 0], parameters: ParameterID.allCases.compactMap { id in id.nativeParameter.map { StoredParameter(address: UInt32($0.rawValue), value: $0.defaultValue) } })
    }
    func testDefaultAndTouchingBlocksAreValid() {
        let empty = SongArrangement()
        XCTAssertEqual(empty.tracks.count, 4)
        XCTAssertEqual(empty.mode, .pattern)
        XCTAssertFalse(empty.loop)
        XCTAssertEqual(empty.durationBeats, 0)
        XCTAssertTrue(empty.isValid)
        let value = song([block(), block(2, pattern: 31, start: 4, duration: 1.0 / 3)])
        XCTAssertTrue(value.isValid)
        XCTAssertEqual(value.durationBeats, 4 + 1.0 / 3)
        XCTAssertEqual(value.tracks[0][0].endBeat, 4)
    }
    func testRejectsUnsortedOverlappingDuplicateAndInvalidBlocks() {
        XCTAssertFalse(song([block(1, start: 4), block(2)]).isValid)
        XCTAssertFalse(song([block(), block(2, start: 3)]).isValid)
        XCTAssertFalse(song([block(), block(1, start: 4)]).isValid)
        var duplicateAcrossTracks = song([block()])
        duplicateAcrossTracks.tracks[3] = [block()]
        XCTAssertFalse(duplicateAcrossTracks.isValid)
        for invalid in [block(0), block(pattern: -1), block(pattern: 32), block(start: -1), block(duration: 0), block(duration: -1), block(start: .infinity), block(start: .nan), block(duration: .nan), block(duration: .infinity), block(start: 65536, duration: 1), block(duration: 65537), block(start: 32768, duration: 1e-20)] {
            XCTAssertFalse(song([invalid]).isValid)
        }
        XCTAssertTrue(song([block(start: 65535, duration: 1)]).isValid)
        XCTAssertFalse(SongArrangement(tracks: [[], [], []]).isValid)
        XCTAssertFalse(SongArrangement(tracks: [[], [], [], [], []]).isValid)
    }
    func testCapacityIsExactAndDurationUsesAllTracks() {
        let blocks = (0..<256).map { block(UInt32($0 + 1), start: Double($0)) }
        // Use nonoverlapping unit-length blocks at the fixed capacity.
        let valid = song(blocks.map { SongBlock(id: $0.id, pattern: 0, startBeat: $0.startBeat, durationBeats: 1) })
        XCTAssertTrue(valid.isValid)
        XCTAssertFalse(song(valid.tracks[0] + [block(257, start: 256)]).isValid)
        var value = valid
        value.tracks[3] = [block(1000, start: 1000, duration: 8)]
        XCTAssertEqual(value.durationBeats, 1008)
    }
    func testVersionSixRoundTripAndOlderVersionsRemainAbsent() throws {
        var value = document()
        value.version = 6
        value.arrangement = song([block(), block(2, start: 8)])
        XCTAssertEqual(try RackDocumentCodec.decodeSong(RackDocumentCodec.encode(value)), value)
        for version in 1...5 {
            value.version = version
            value.arrangement = nil
            let data = try RackDocumentCodec.encode(value)
            XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("arrangement"))
            XCTAssertNil(try RackDocumentCodec.decodeSong(data).arrangement)
            value.arrangement = song([block()])
            XCTAssertThrowsError(try value.validate())
        }
        value.version = 6
        value.arrangement = song([block(0)])
        XCTAssertThrowsError(try value.validate())
    }
    func testSnapshotCopyOnWriteAndPatternEditsRetainArrangement() {
        let arrangement = song([block(4, pattern: 9, start: 2, duration: 6)])
        var original = RackPatternSnapshot()
        XCTAssertEqual(original.storage.song.revision, 0)
        original.setSongArrangement(arrangement)
        let revision = original.storage.song.revision
        XCTAssertEqual(original.storage.song.enabled, 1)
        XCTAssertEqual(original.storage.song.loop, 1)
        XCTAssertEqual(original.storage.song.durationBeats, 8)
        XCTAssertEqual(rt_song_count(original.storagePointer, 0), 1)
        var edited = original
        edited.select(unit: .tb303One, id: PatternID(bank: 0, slot: 3)!)
        XCTAssertEqual(rt_song_block(edited.storagePointer, 0, 0).id, 4)
        edited.setSongArrangement(nil)
        XCTAssertGreaterThan(edited.storage.song.revision, revision)
        XCTAssertEqual(rt_song_count(edited.storagePointer, 0), 0)
        XCTAssertEqual(rt_song_count(original.storagePointer, 0), 1)
        original.setSongArrangement(song([block(0)]))
        XCTAssertEqual(original.storage.song.revision, revision)
        XCTAssertEqual(rt_song_block(original.storagePointer, 0, 0).id, 4)
        original.setSongArrangement(arrangement)
        XCTAssertGreaterThan(original.storage.song.revision, revision)
        let copied = rt_rack_create()!
        defer { rt_rack_destroy(copied) }
        rt_copy_rack(copied, original.storagePointer)
        XCTAssertEqual(copied.pointee.song.revision, original.storage.song.revision)
        XCTAssertEqual(rt_song_block(copied, 0, 0).pattern, 9)
        XCTAssertEqual(rt_song_block(copied, 0, 0).startBeat, 2)
        XCTAssertEqual(rt_song_block(copied, 0, 0).durationBeats, 6)
    }
    func testCSettersRejectInvalidBlocksAndClearAllTracks() {
        let rack = rt_rack_create()!
        defer { rt_rack_destroy(rack) }
        XCTAssertTrue(rt_song_set_block(rack, 0, 0, 1, 0, 0, 4))
        XCTAssertFalse(rt_song_set_block(rack, 0, 1, 2, 0, 3, 4))
        XCTAssertFalse(rt_song_set_block(rack, 1, 0, 1, 0, 0, 4))
        XCTAssertFalse(rt_song_set_block(rack, 4, 0, 3, 0, 0, 4))
        XCTAssertFalse(rt_song_set_block(rack, 1, 0, 3, 0, 32768, 1e-20))
        XCTAssertFalse(rt_song_set_block(rack, 0, 256, 3, 0, 0, 4))
        XCTAssertFalse(rt_song_set_block(rack, 0, 2, 3, 0, 8, 4))
        XCTAssertTrue(rt_song_set_block(rack, 0, 1, 2, 31, 4, 4))
        rt_song_configure(rack, 1, 1, 8)
        XCTAssertEqual(rack.pointee.song.durationBeats, 8)
        rt_song_clear(rack)
        for unit in 0..<4 { XCTAssertEqual(rt_song_count(rack, UInt32(unit)), 0) }
        XCTAssertEqual(rack.pointee.song.enabled, 0)
        XCTAssertEqual(rack.pointee.song.durationBeats, 0)
    }
}
