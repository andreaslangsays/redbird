import XCTest
import SwiftUI
import AppKit
import RedbirdCore
@testable import Redbird

@MainActor final class LinnDrumIntegrationTests: XCTestCase {
    func testSongAndPresetRoundTripPreserveLinnDrumPatch() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }

        engine.tr909State.setLinnEngine(.linn1984)
        engine.tr909State.applyLinnPercussionSet()
        engine.tr909State.linnPans[LinnDrumSocket.sd.rawValue] = 0.2
        engine.tr909State.linnPans[LinnDrumSocket.hh.rawValue] = 0.8
        engine.tr909State.linnExtraTunes[0] = 0.75

        let song = engine.songDocument(title: "Linn Session")
        let data = try RackDocumentCodec.encode(song)
        let decoded = try RackDocumentCodec.decodeSong(data)
        XCTAssertEqual(decoded.linnDrumPatch, engine.tr909State.linnDrumPatch)

        // Restore into a fresh engine and verify full fidelity.
        let other = AudioEngine(startDevice: false, startPolling: false)
        defer { other.shutdown() }
        try other.restoreSong(decoded)
        XCTAssertEqual(other.tr909State.engineKind, .linn1984)
        XCTAssertEqual(other.tr909State.linnChipIDs, engine.tr909State.linnChipIDs)
        XCTAssertEqual(other.tr909State.linnPans, engine.tr909State.linnPans)
        XCTAssertEqual(other.tr909State.linnExtraTunes, engine.tr909State.linnExtraTunes)

        // Instrument & Rack preset round-trip.
        let instPreset = try engine.instrumentPreset(unit: 3, name: "Linn 9000 Perc")
        XCTAssertEqual(instPreset.engine, Drum909EngineKind.linn1984.descriptor)
        XCTAssertEqual(instPreset.linnDrumPatch, engine.tr909State.linnDrumPatch)
        let presetData = try RackDocumentCodec.encode(PresetDocument.instrument(instPreset))
        let decodedPreset = try JSONDecoder().decode(PresetDocument.self, from: presetData)
        try decodedPreset.validate()

        let third = AudioEngine(startDevice: false, startPolling: false)
        defer { third.shutdown() }
        try third.restorePreset(decodedPreset, unit: 3)
        XCTAssertEqual(third.tr909State.linnDrumPatch, engine.tr909State.linnDrumPatch)
    }

    func testRack909PanelKeepsFixedHeightAcrossAllDrum2Engines() {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        var target: Int? = nil
        let binding = Binding<Int?>(get: { target }, set: { target = $0 })
        for kind in Drum909EngineKind.allCases {
            engine.tr909State.setLinnEngine(kind)
            let root = Rack909Panel(engine: engine, editorTarget: binding)
                .frame(width: 554)
                .environmentObject(RackMIDILearnSession())
            let host = NSHostingView(rootView: root)
            XCTAssertEqual(host.fittingSize.height, RackDesignLayout.drumHeight, accuracy: 0.5, "Height drift in mode \(kind)")
        }
    }

    func testAudioUnitFullStateRoundTripsLinnDrumPatch() throws {
        let au = try RackAudioUnit(componentDescription: RackAudioUnit.componentDescription)
        au.sampleURLs = DrumSampleManager.bundledURLs()
        let engine = makeAudioUnitEditorEngine(unit: au)
        defer { engine.shutdown() }

        engine.tr909State.setLinnEngine(.linn1982)
        engine.tr909State.setLinnChip("R_SNGATED", socket: .sd)
        engine.tr909State.linnPans[LinnDrumSocket.cp.rawValue] = 0.85
        au.updateSongDocument(engine.songDocument(title: "AU Linn"))

        let savedState = try XCTUnwrap(au.fullState)
        let au2 = try RackAudioUnit(componentDescription: RackAudioUnit.componentDescription)
        au2.sampleURLs = DrumSampleManager.bundledURLs()
        au2.fullState = savedState
        XCTAssertNil(au2.stateError)
        XCTAssertEqual(au2.parameterValue(.d9Engine), Float(Drum909EngineKind.linn1982.rawValue))
        XCTAssertEqual(au2.parameterValue(.d9LinnPanCP), 0.85, accuracy: 0.001)
        let chipVal = au2.parameterValue(.d9LinnChipSD)
        XCTAssertEqual(LinnDrumCatalog.chipID(forParameterValue: chipVal), "R_SNGATED")
    }
}
