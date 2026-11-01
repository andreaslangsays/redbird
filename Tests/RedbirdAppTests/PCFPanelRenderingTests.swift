import XCTest
import AppKit
import SwiftUI
import RedbirdCore
import AVFoundation
@testable import Redbird

@MainActor final class PCFPanelRenderingTests: XCTestCase {
    func testMountedCurveFollowsActualOutputSampleRate() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        engine.fxState.pcfFreq = 1
        engine.fxState.pcfAmt = 0
        // The original nominal cutoff fits 44.1 kHz and above. Exercise the
        // actual lower-rate ceiling instead of the replaced 12 kHz curve.
        try engine.reconfigure(sampleRate: 22050)
        let view = NSHostingView(rootView: RackEffectsHost(engine: engine).environmentObject(RackMIDILearnSession()))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 190, height: 1028), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = view; window.orderFront(nil)
        defer { window.orderOut(nil) }
        func pixels() throws -> Data {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            view.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        }
        let lowRate = try pixels()
        try engine.reconfigure(sampleRate: 96000)
        XCTAssertNotEqual(try pixels(), lowRate, "The physical cutoff ceiling changes with output rate")
    }

    func testAudioUnitPreviewTempoTracksHostMusicalContext() throws {
        let unit = try RackAudioUnit(componentDescription: RackAudioUnit.componentDescription, options: [])
        unit.sampleURLs = DrumSampleManager.bundledURLs()
        unit.musicalContextBlock = { bpm, _, _, _, _, _ in bpm?.pointee = 75; return true }
        try unit.allocateRenderResources()
        defer { unit.deallocateRenderResources() }
        let engine = makeAudioUnitEditorEngine(unit: unit)
        let buffers = AudioBufferList.allocate(maximumBuffers: 2)
        defer { buffers.unsafeMutablePointer.deallocate() }
        for i in 0..<2 { buffers[i] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 0, mData: nil) }
        var flags = AudioUnitRenderActionFlags(), time = AudioTimeStamp()
        XCTAssertEqual(unit.internalRenderBlock(&flags, &time, 256, 0, buffers.unsafeMutablePointer, nil, nil), noErr)
        engine.pollTelemetry()
        XCTAssertEqual(engine.clock.bpm, 75, accuracy: 0.001)
    }

    func testPCFPanelFitsRackWidthAndExportsPreview() throws {
        let state = MasterFXState()
        state.pcfPattern = 9
        let view = NSHostingView(rootView: RackEffectsPanel(state: state, meter: VUMeterState(), backend: .cxxDirect, bpm: 120)
            .environmentObject(RackMIDILearnSession()))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 190, height: 1028), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = view
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(view.fittingSize.width, 190, accuracy: 1)
        XCTAssertLessThanOrEqual(view.fittingSize.height, 1028)
        if let path = ProcessInfo.processInfo.environment["REDBIRD_PCF_SNAPSHOT"] {
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: path))
        }
    }

    func testHorizontalEffectsBarFitsRackWidthAndReflectsBindings() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        let defaults = UserDefaults.standard
        let oldExp = defaults.object(forKey: "rackEffectsExpanded")
        defaults.set(true, forKey: "rackEffectsExpanded")
        defer {
            if let oldExp { defaults.set(oldExp, forKey: "rackEffectsExpanded") }
            else { defaults.removeObject(forKey: "rackEffectsExpanded") }
        }
        let root = RackHorizontalEffectsBar(engine: engine)
            .environmentObject(RackMIDILearnSession())
        let view = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: Int(RackDesignLayout.width), height: 300),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = view
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        view.layoutSubtreeIfNeeded()

        XCTAssertEqual(view.fittingSize.width, RackDesignLayout.width, accuracy: 1)
        XCTAssertGreaterThan(view.fittingSize.height, 100)
        XCTAssertLessThanOrEqual(view.fittingSize.height, 220)

        // Collapsed height check
        defaults.set(false, forKey: "rackEffectsExpanded")
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(view.fittingSize.height, RackHorizontalEffectsBar.collapsedHeight, accuracy: 1)
    }
}
