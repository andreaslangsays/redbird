import XCTest
import AppKit
import SwiftUI
import Combine
import RedbirdCore
import RealtimeSupport
@testable import Redbird

@MainActor final class MixerPanelStateTests:XCTestCase {
    func testIndependentEffectsAndGlobalClearsPreserveOtherControls() {
        let engine=AudioEngine(startDevice:false,startPolling:false);defer{engine.shutdown()}
        engine.synth1State.volume=0.37;engine.synth2State.pan=0.23
        engine.synth1State.isMixOn=false;engine.tr909State.isMixOn=false
        engine.soloState.toggle(unit:0);engine.soloState.toggle(unit:2)
        engine.setMixerMix(unit:1,effect:.pcf,value:0.42)
        engine.synth1State.compOn=true;engine.synth2State.compOn=true;engine.tr808State.compOn=true
        XCTAssertTrue(engine.synth1State.compOn && engine.synth2State.compOn && engine.tr808State.compOn)
        let configuration=engine.mixerState.configuration
        engine.clearMixerMutes()
        XCTAssertTrue(engine.synth1State.isMixOn && engine.tr909State.isMixOn)
        XCTAssertEqual(engine.soloState.mask,5)
        XCTAssertEqual(engine.synth1State.volume,0.37);XCTAssertEqual(engine.synth2State.pan,0.23)
        engine.tr808State.isMixOn=false;engine.soloState.reset()
        XCTAssertFalse(engine.tr808State.isMixOn);XCTAssertEqual(engine.soloState.mask,0)
        XCTAssertEqual(engine.mixerState.configuration,configuration)
        engine.synth2State.pcfOn=true;engine.synth2State.pcfOn=false;engine.fxState.pcfOn=false
        XCTAssertEqual(engine.mixerMix(unit:1,effect:.pcf),0.42)
    }
    func testLegacyUpgradeUsesCurrentRoutesAndPersistsAtomically() throws {
        let engine=AudioEngine(startDevice:false,startPolling:false);defer{engine.shutdown()}
        engine.restoreMixer(nil)
        engine.synth1State.distOn=true;engine.tr808State.compOn=true
        engine.setMixerMix(unit:1,effect:.pcf,value:0.25)
        let configuration=try XCTUnwrap(engine.mixerState.configuration)
        XCTAssertEqual(configuration.channels[0].distortion,1)
        XCTAssertEqual(configuration.channels[3].distortion,0)
        XCTAssertEqual(configuration.channels[2].compressor,1)
        XCTAssertEqual(configuration.channels[1].pcf,0.25)
        let doc=engine.songDocument(title:"Mixer")
        XCTAssertEqual(doc.version,5);XCTAssertEqual(doc.mixerConfiguration,configuration)
        let restored=AudioEngine(startDevice:false,startPolling:false);defer{restored.shutdown()}
        try restored.restoreSong(RackDocumentCodec.decodeSong(RackDocumentCodec.encode(doc)))
        XCTAssertEqual(restored.mixerState.configuration,configuration)
        XCTAssertTrue(restored.synth1State.distOn);XCTAssertTrue(restored.tr808State.compOn)
    }
    func testFullMailboxMixerChangePrecedesDependentRoutesWithoutDroppingNote() throws {
        let mailbox=EngineMailbox()
        let c=EngineController(mailbox:mailbox)
        for _ in 0..<1024 { XCTAssertTrue(mailbox.trySubmit(.testValue(0))) }
        var configuration=MixerConfiguration();configuration.channels[3].compressor=0.63
        c.setMixerConfiguration(configuration)
        XCTAssertNil(c.setParameter(.s1CompOn,value:1));XCTAssertNil(c.setParameter(.s2CompOn,value:1))
        c.liveNoteOn(unit:1,note:48,velocity:0.8)
        for _ in 0..<1024 { _=mailbox.pop() }
        c.flushPending()
        let batch=try XCTUnwrap(mailbox.pop())
        XCTAssertEqual(batch.storage.kind,12);XCTAssertEqual(batch.storage.value,1)
        withUnsafeBytes(of:batch.storage.mixer) { bytes in XCTAssertEqual(bytes.bindMemory(to:Float.self)[11],0.63) }
        XCTAssertEqual(mailbox.pop()?.storage.parameter,ParameterID.s1CompOn.rawValue)
        XCTAssertEqual(mailbox.pop()?.storage.parameter,ParameterID.s2CompOn.rawValue)
        XCTAssertEqual(mailbox.pop()?.storage.kind,6)
    }
    func testRackPresetRetainsIndependentMixesAndInstrumentPresetLeavesThemAlone() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        engine.setMixerMix(unit: 0, effect: .pcf, value: 0.31)
        engine.setMixerMix(unit: 3, effect: .compressor, value: 0.72)
        engine.synth1State.compOn = true
        engine.synth2State.compOn = true
        let saved = engine.mixerState.configuration
        let document = PresetDocument.rack(try engine.rackPreset(name: "Independent FX"))
        XCTAssertEqual(document.version, 2)
        let decoded = try PresetCodec.decode(PresetCodec.encode(document))
        engine.restoreMixer(nil)
        try engine.restorePreset(decoded, unit: nil)
        XCTAssertEqual(engine.mixerState.configuration, saved)
        XCTAssertTrue(engine.synth1State.compOn && engine.synth2State.compOn)
        let instrument = try engine.instrumentPreset(unit: 0, name: "Voice")
        try engine.restorePreset(.instrument(instrument), unit: 1)
        XCTAssertEqual(engine.mixerState.configuration, saved)
    }
    func testMixEditingDoesNotPublishWholeRackInvalidations() {
        let engine=AudioEngine(startDevice:false,startPolling:false);defer{engine.shutdown()}
        var changes=0;let token=engine.objectWillChange.sink{changes+=1}
        for i in 0..<100 { engine.setMixerMix(unit:0,effect:.distortion,value:Float(i)/100) }
        XCTAssertEqual(changes,0)
        withExtendedLifetime(token){}
    }
}


extension MixerPanelStateTests {
    func testExpandedMixerFitsRackAndExportsOffscreenPreview() throws {
        let defaults = UserDefaults.standard
        let previousExpansion = defaults.object(forKey: "rackMixerExpanded")
        defaults.set(true, forKey: "rackMixerExpanded")
        defer {
            if let previousExpansion {
                defaults.set(previousExpansion, forKey: "rackMixerExpanded")
            } else {
                defaults.removeObject(forKey: "rackMixerExpanded")
            }
        }

        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        engine.synth1State.volume = 0.72
        engine.synth2State.pan = 0.3
        engine.tr808State.isMixOn = false
        engine.soloState.toggle(unit: 0)
        engine.soloState.toggle(unit: 3)
        engine.setMixerMix(unit: 0, effect: .pcf, value: 0.42)
        engine.setMixerMix(unit: 1, effect: .distortion, value: 0.65)
        engine.setMixerMix(unit: 2, effect: .compressor, value: 0.28)
        engine.fxState.compOn = false

        let root = RackMixerPanel(engine: engine)
            .environmentObject(RackMIDILearnSession())
        let view = NSHostingView(rootView: root)
        let size = NSSize(width: RackDesignLayout.width, height: RackMixerPanel.expandedHeight)
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -10000, y: -10000), size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(view.fittingSize.width, RackDesignLayout.width, accuracy: 1)
        XCTAssertEqual(view.fittingSize.height, RackMixerPanel.expandedHeight, accuracy: 1)

        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        XCTAssertGreaterThan(png.count, 1000, "The preview must contain the rendered mixer")
        let projectRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let output = projectRoot.appendingPathComponent(".build/mixer-panel.png")
        try FileManager.default.createDirectory(at: output.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try png.write(to: output)
    }
}
