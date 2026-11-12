import XCTest
@testable import RedbirdCore

final class SongAutomationDocumentTests: XCTestCase {
    private func point(_ beat: Double, _ value: Float) -> SongAutomationPoint { .init(beat: beat, value: value) }
    private func lane(_ id: ParameterID, _ points: [SongAutomationPoint], base: Float = 0.1) -> SongAutomationLane {
        .init(address: id.automationAddress!, baseValue: base, points: points)
    }
    private func lane(_ points: [SongAutomationPoint], base: Float = 0.1) -> SongAutomationLane { lane(.s1Cutoff, points, base: base) }
    private func document(_ lanes: [SongAutomationLane]) -> SongAutomationDocument {
        var result = SongAutomationDocument()
        result.tracks[0] = .init(enabled: true, lanes: lanes)
        return result
    }
    func testDefaultAndMetadataInventory() throws {
        let empty = SongAutomationDocument()
        XCTAssertEqual(empty.tracks.count, 5)
        XCTAssertTrue(empty.tracks.allSatisfy { !$0.enabled && $0.lanes.isEmpty })
        XCTAssertTrue(empty.isValid)
        XCTAssertEqual(empty.totalPointCount, 0)
        let excluded = Set([ParameterID.tempo, .shuffle, .trim303One, .trim303Two, .trim808, .trim909, .peakProtection]
            + ParameterID.engineTrimIDs + ParameterID.filterSlopeIDs + ParameterID.resonanceScaleIDs
            + ParameterID.waveSkewIDs + ParameterID.analogDriftIDs + ParameterID.filterOrderIDs + ParameterID.lfoRateIDs)
        var addresses = Set<UInt32>()
        for id in ParameterID.allCases {
            if excluded.contains(id) {
                XCTAssertNil(id.automationOwner, "\(id)")
                XCTAssertNil(id.automationAddress, "\(id)")
                XCTAssertNil(id.automationValidated(0.5), "\(id)")
            } else {
                let address = try XCTUnwrap(id.automationAddress, "\(id)")
                XCTAssertEqual(address, UInt32(id.audioUnitAddress))
                XCTAssertNotNil(id.automationOwner, "\(id)")
                XCTAssertEqual(ParameterID.automationParameter(address: address), id)
                XCTAssertTrue(addresses.insert(address).inserted)
                XCTAssertNotNil(id.automationValidated(0.5))
            }
        }
        XCTAssertNil(ParameterID.automationParameter(address: .max))
        XCTAssertEqual(ParameterID.s1Engine.automationOwner, .synthOne)
        XCTAssertEqual(ParameterID.s2Motion.automationOwner, .synthTwo)
        XCTAssertEqual(ParameterID.d8CompMix.automationOwner, .tr808)
        XCTAssertEqual(ParameterID.d9PcfMix.automationOwner, .tr909)
        XCTAssertEqual(ParameterID.mixerEnabled.automationOwner, .fxMaster)
        XCTAssertEqual(ParameterID.customPcfBandpass.automationOwner, .fxMaster)
        XCTAssertEqual(ParameterID.s1Waveform.automationValidated(0.7), 1)
        XCTAssertEqual(ParameterID.fxDelaySteps.automationValidated(3.2), 3)
        XCTAssertEqual(ParameterID.s1Engine.automationValidated(3.8), 4)
        XCTAssertEqual(ParameterID.s1Cutoff.automationValidated(2), 1)
        XCTAssertNil(ParameterID.s1Cutoff.automationValidated(.nan))
    }
    func testStrictValidationAndAtomicFailures() throws {
        let valid = document([lane([point(0, 0.2), point(65536, 0.7)])])
        try valid.validate()
        for points in [[point(1, 0.1), point(1, 0.2)], [point(2, 0.1), point(1, 0.2)], [point(-1, 0.1)], [point(.nan, 0.1)], [point(65537, 0.1)], [point(0, .infinity)], [point(0, 2)]] {
            XCTAssertFalse(document([lane(points)]).isValid)
        }
        XCTAssertFalse(document([lane(.s1Waveform, [point(0, 0.3)])]).isValid)
        XCTAssertFalse(document([lane(.s2Cutoff, [point(0, 0.3)])]).isValid)
        XCTAssertFalse(document([SongAutomationLane(address: .max, baseValue: 0, points: [])]).isValid)
        XCTAssertFalse(document([SongAutomationLane(address: UInt32(ParameterID.tempo.audioUnitAddress), baseValue: 120, points: [])]).isValid)
        XCTAssertFalse(document([lane(.s1Waveform, [], base: 0.3)]).isValid)
        XCTAssertFalse(document([lane([point(0, 0.3)], base: .nan)]).isValid)
        XCTAssertFalse(document([lane([]), lane([])]).isValid)
        XCTAssertFalse(SongAutomationDocument(tracks: []).isValid)
        XCTAssertThrowsError(try valid.replacing(owner: .synthOne, captured: [lane([])], endBeat: 2))
        XCTAssertThrowsError(try valid.replacing(owner: .synthOne, captured: [lane([point(3, 0.2)])], endBeat: 2))
        XCTAssertThrowsError(try valid.replacing(owner: .synthOne, captured: [lane([point(1, 0.2)])], endBeat: .nan))
        XCTAssertThrowsError(try valid.replacing(owner: .synthOne, captured: [lane(.s2Cutoff, [point(1, 0.2)])], endBeat: 2))
        XCTAssertThrowsError(try valid.replacing(owner: .synthOne, captured: [lane([point(1, .nan)])], endBeat: 2))
        XCTAssertThrowsError(try valid.replacing(owner: .synthOne, captured: [lane([point(1, 0.2)]), lane([point(1, 0.3)])], endBeat: 2))
        XCTAssertEqual(valid.tracks[0].lanes[0].points, [point(0, 0.2), point(65536, 0.7)])
    }
    func testMergePreservesOutsideIntervalBaselineAndUntouchedLanes() throws {
        let untouched = lane(.s1Pan, [point(1, 0.6)], base: 0.5)
        let old = document([lane([point(1, 0.2), point(4, 0.4), point(8, 0.8), point(12, 0.9)]), untouched])
        let result = try old.replacing(owner: .synthOne, captured: [lane([point(3, 0.6), point(5, 0.7)], base: 0.2)], endBeat: 7)
        XCTAssertEqual(result.tracks[0].lanes[0], lane([point(1, 0.2), point(3, 0.6), point(5, 0.7), point(7, 0.4), point(8, 0.8), point(12, 0.9)]))
        XCTAssertEqual(result.tracks[0].lanes[1], untouched)
        XCTAssertEqual(old.tracks[0].lanes[0].points.count, 4)
        let beyond = try old.replacing(owner: .synthOne, captured: [lane([point(20, 0.6)])], endBeat: 24)
        XCTAssertEqual(beyond.tracks[0].lanes[0].points.last, point(20, 0.6))
    }
    func testMergeSameBeatLastWinsAndExactEndManualWins() throws {
        let old = document([lane([point(2, 0.2), point(6, 0.4), point(9, 0.9)])])
        let result = try old.replacing(owner: .synthOne, captured: [lane([point(3, 0.5), point(3, 0.6), point(6, 0.7)])], endBeat: 6)
        XCTAssertEqual(result.tracks[0].lanes[0].points, [point(2, 0.2), point(3, 0.6), point(6, 0.7), point(9, 0.9)])
        let instant = try old.replacing(owner: .synthOne, captured: [lane([point(6, 0.8)])], endBeat: 6)
        XCTAssertEqual(instant.tracks[0].lanes[0].points, [point(2, 0.2), point(6, 0.8), point(9, 0.9)])
        let new = try SongAutomationDocument().replacing(owner: .synthOne, captured: [lane([point(3, 0.5)], base: 0.25)], endBeat: 6)
        XCTAssertEqual(new.tracks[0].lanes[0].baseValue, 0.25)
        XCTAssertEqual(new.tracks[0].lanes[0].points, [point(3, 0.5)])
        let beforeFirst = try document([lane([point(9, 0.9)])]).replacing(owner: .synthOne, captured: [lane([point(1, 0.5)])], endBeat: 3)
        XCTAssertEqual(beforeFirst.tracks[0].lanes[0].points, [point(1, 0.5), point(3, 0.1), point(9, 0.9)])
        let oldExactEnd = try old.replacing(owner: .synthOne, captured: [lane([point(3, 0.5)])], endBeat: 6)
        XCTAssertEqual(oldExactEnd.tracks[0].lanes[0].points, [point(2, 0.2), point(3, 0.5), point(6, 0.4), point(9, 0.9)])
    }
    func testCapacityAndMergeFailureAreAtomic() throws {
        let count = SongAutomationDocument.maximumPoints
        let points = (0..<count).map { point(Double($0) / 4, 0.2) }
        let full = document([lane(points)])
        XCTAssertTrue(full.isValid)
        XCTAssertEqual(full.totalPointCount, count)
        XCTAssertFalse(document([lane(points + [point(65536, 0.2)])]).isValid)
        XCTAssertThrowsError(try full.replacing(owner: .synthOne, captured: [lane(.s1Pan, [point(0, 0.5)])], endBeat: 1))
        XCTAssertEqual(full.totalPointCount, count)
    }
    func testVersionSevenAndLegacySongRoundTrips() throws {
        var song = RackSongDocument(title: "Automation", patterns303One: Array(repeating: .empty(), count: 32), patterns303Two: Array(repeating: .empty(), count: 32), patterns808: Array(repeating: TR808Pattern(), count: 32), patterns909: Array(repeating: TR909Pattern(), count: 32), selections: [0, 0, 0, 0], parameters: ParameterID.allCases.compactMap { id in id.nativeParameter.map { StoredParameter(address: UInt32($0.rawValue), value: $0.defaultValue) } })
        for version in 1...6 {
            song.version = version
            XCTAssertNil(try RackDocumentCodec.decodeSong(RackDocumentCodec.encode(song)).automation)
            song.automation = SongAutomationDocument()
            XCTAssertThrowsError(try song.validate())
            song.automation = nil
        }
        song.version = 7
        song.automation = document([lane([point(1, 0.4)])])
        XCTAssertEqual(try RackDocumentCodec.decodeSong(RackDocumentCodec.encode(song)), song)
        song.automation?.tracks.removeLast()
        XCTAssertThrowsError(try RackDocumentCodec.decodeSong(RackDocumentCodec.encode(song)))
    }
}
