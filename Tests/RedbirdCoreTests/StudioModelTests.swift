import XCTest
@testable import RedbirdCore

final class StudioModelTests: XCTestCase {
    func testDefaultStudioProjectIsValidAndLean() throws {
        let project = StudioProjectDocument.defaultProject()
        XCTAssertEqual(project.tracks.count, 2)
        XCTAssertEqual(project.tracks[0].kind, .drums)
        XCTAssertEqual(project.tracks[1].kind, .synth)
        try project.validate()

        let encoded = try StudioDocumentCodec.encode(project)
        let decoded = try StudioDocumentCodec.decode(encoded)
        XCTAssertEqual(decoded, project)
    }

    func testFlexibleTrackCombinationsValidateUpTo32Tracks() throws {
        var project = StudioProjectDocument(title: "Flexible Mix")
        let pattern = DrumPatternData.starterGroove()
        project.drumPatterns[pattern.id] = pattern

        // 5 individual synths + 3 drum machines (808, 909, Linn)
        let engines: [SynthEngineKind] = [.tb303, .mini3, .junoDCO, .supersaw, .fm2]
        for (idx, engine) in engines.enumerated() {
            var config = SynthTrackConfig.starter(for: engine)
            config.filterSlope = idx.isMultiple(of: 2) ? 24 : 12
            config.analogDrift = Float(idx) * 0.1
            project.tracks.append(
                StudioTrack(
                    name: "Synth \(idx + 1) (\(engine.title))",
                    color: .cyan,
                    instrument: .synth(config),
                    clips: [
                        TrackClip(name: "Free Take", startBeat: Double(idx * 4), durationBeats: 8, payload: .midi(.starterBassline()))
                    ]
                )
            )
        }
        let kits: [UnifiedDrumKit] = [.classic808(), .classic909(), .linnDrum(era: 1)]
        for kit in kits {
            project.tracks.append(
                StudioTrack(
                    name: kit.name,
                    color: .amber,
                    instrument: .drums(kit),
                    clips: [
                        TrackClip(name: "Beat", startBeat: 0, durationBeats: 16, payload: .drumPattern(patternID: pattern.id))
                    ]
                )
            )
        }
        project.selectedTrackID = project.tracks.first?.id
        try project.validate()

        let data = try StudioDocumentCodec.encode(project)
        let roundtripped = try StudioDocumentCodec.decode(data)
        XCTAssertEqual(roundtripped.tracks.count, 8)
        XCTAssertEqual(roundtripped, project)
    }

    func testIndividualDrumAccentIsPerPadAndStep() {
        var pattern = DrumPatternData(stepCount: 16)
        pattern.setCell(pad: 0, step: 4, .hit(velocity: 96, accent: false))
        pattern.setCell(pad: 1, step: 4, .hit(velocity: 120, accent: true, flam: true))
        pattern.setCell(pad: 7, step: 4, .hit(velocity: 70, accent: false))

        XCTAssertFalse(pattern.cell(pad: 0, step: 4).accent)
        XCTAssertTrue(pattern.cell(pad: 1, step: 4).accent)
        XCTAssertTrue(pattern.cell(pad: 1, step: 4).flam)
        XCTAssertFalse(pattern.cell(pad: 7, step: 4).accent)

        pattern.shift(by: 1)
        XCTAssertTrue(pattern.cell(pad: 1, step: 5).accent)
        XCTAssertFalse(pattern.cell(pad: 0, step: 5).accent)
    }

    func testRejectsMoreThan32TracksAndOverlappingClips() {
        var tooMany = StudioProjectDocument()
        for i in 0..<33 {
            tooMany.tracks.append(StudioTrack(name: "T\(i)", instrument: .synth(.starter(for: .tb303))))
        }
        XCTAssertThrowsError(try tooMany.validate())

        var overlapping = StudioProjectDocument()
        overlapping.tracks.append(
            StudioTrack(
                name: "Synth",
                instrument: .synth(.starter(for: .mini3)),
                clips: [
                    TrackClip(name: "A", startBeat: 0, durationBeats: 4, payload: .midi(.starterBassline())),
                    TrackClip(name: "B", startBeat: 2, durationBeats: 4, payload: .midi(.starterBassline()))
                ]
            )
        )
        XCTAssertThrowsError(try overlapping.validate())
    }
}
