import XCTest
import AppKit
import Combine
import SwiftUI
import RedbirdCore
import RedbirdNativeEngine
@testable import Redbird

@MainActor final class SynthScopeViewTests: XCTestCase {
    func testDisabledOrDetachedScopeDoesNotReadAndRepeatedConfigurationOwnsOneTimer() {
        let source = RenderKernel(backend: .cxxDirect)
        let view = NativeSynthScopeView(frame: NSRect(x: 0, y: 0, width: 200, height: 60))
        for _ in 0..<20 { view.configure(source: source, unit: 0, enabled: false) }
        view.poll(at: 1)
        XCTAssertEqual(view.readCount, 0)
        XCTAssertFalse(view.captureActive)
        XCTAssertEqual(view.timerCreationCount, 1)
        view.configure(source: source, unit: 0, enabled: true)
        view.poll(at: 2)
        XCTAssertEqual(view.readCount, 0)
        view.disconnect()
        XCTAssertFalse(view.hasTimer)
    }
    func testVisibleScopeIsRateLimitedAndClearsOnSourceChange() {
        let window = ScopeTestWindow(contentRect: NSRect(x: 0,y: 0,width: 300,height: 100), styleMask: [.titled], backing: .buffered, defer: false)
        let view = NativeSynthScopeView(frame: NSRect(x: 0,y: 0,width: 200,height: 60))
        let container = NSView(frame: NSRect(x: 0,y: 0,width: 300,height: 100))
        container.addSubview(view); window.contentView = container
        window.orderFrontRegardless()
        defer { view.disconnect(); window.orderOut(nil) }
        let source = RenderKernel(backend: .cxxDirect)
        view.configure(source: source, unit: 1, enabled: true)
        XCTAssertTrue(view.captureActive)
        for i in 0..<100 { view.poll(at: Double(i)/1000) }
        XCTAssertLessThanOrEqual(view.readCount, 2)
        let revision = view.displayRevision
        view.configure(source: RenderKernel(backend: .cxxDirect), unit: 1, enabled: true)
        XCTAssertGreaterThan(view.displayRevision, revision)
        XCTAssertTrue(view.captureActive)
        view.isHidden = true
        view.poll(at: 1)
        XCTAssertFalse(view.captureActive)
        let reads = view.readCount
        view.poll(at: 2)
        XCTAssertEqual(view.readCount, reads)
        view.isHidden = false
        view.poll(at: 3)
        XCTAssertTrue(view.captureActive)
        view.setFrameOrigin(NSPoint(x: 1000, y: 0)); view.poll(at: 4)
        XCTAssertFalse(view.captureActive)
        view.setFrameOrigin(.zero); view.poll(at: 5)
        XCTAssertTrue(view.captureActive)
    }
    func testRealFramesClearOnPanicEngineChangeAndNeverInvalidatePanel() throws {
        let host = AudioEngine(startDevice: false, startPolling: false)
        let panel = RackPresentationObserver.bass(host.synth1State)
        var panelUpdates = 0
        let token = panel.objectWillChange.sink { panelUpdates += 1 }
        let window = ScopeTestWindow(contentRect: NSRect(x: 0,y: 0,width: 300,height: 100), styleMask: [.titled], backing: .buffered, defer: false)
        let view = NativeSynthScopeView(frame: NSRect(x: 0,y: 0,width: 200,height: 60))
        window.contentView = view; window.orderFrontRegardless()
        defer { view.disconnect(); window.orderOut(nil); host.shutdown() }
        view.configure(source: host.synthScopeSource, unit: 0, enabled: true)
        host.controller.liveNoteOn(unit: 0, note: 48, velocity: 1)
        render(host, count: 2300); view.poll(at: 0)
        XCTAssertTrue(view.hasEnvelope)
        XCTAssertEqual(panelUpdates, 0)
        let revision = view.displayRevision
        view.poll(at: 0.05)
        XCTAssertEqual(view.displayRevision, revision, "No frame or generation change needs no redraw")
        host.controller.livePanic()
        render(host, count: 1); view.poll(at: 0.1)
        XCTAssertFalse(view.hasEnvelope)
        XCTAssertEqual(panelUpdates, 0)
        for (index, kind) in SynthEngineKind.allCases.enumerated() {
            host.synth1State.engineKind = kind
            render(host, count: 1); view.poll(at: 1 + Double(index))
            XCTAssertFalse(view.hasEnvelope)
            host.controller.liveNoteOn(unit: 0, note: 48, velocity: 1)
            render(host, count: 2300); view.poll(at: 1.1 + Double(index))
            XCTAssertTrue(view.hasEnvelope)
        }
        try host.reconfigure(sampleRate: 48000)
        view.configure(source: host.synthScopeSource, unit: 0, enabled: true)
        XCTAssertFalse(view.hasEnvelope)
        XCTAssertTrue(view.captureActive)
        host.controller.liveNoteOn(unit: 0, note: 48, velocity: 1)
        render(host, count: 2300); view.poll(at: 9)
        XCTAssertTrue(view.hasEnvelope)
        let reads = view.readCount
        window.orderOut(nil); view.poll(at: 10)
        XCTAssertFalse(view.captureActive)
        XCTAssertEqual(view.readCount, reads)
        withExtendedLifetime(token) {}
    }
    func testMountedPanelAutomaticallyReplacesScopeSourceWithoutManualConfiguration() throws {
        let host = AudioEngine(startDevice: false, startPolling: false)
        let presentation = RackPresentationObserver.bass(host.synth1State)
        var panelChanges = 0
        let token = presentation.objectWillChange.sink { panelChanges += 1 }
        let root = RackSynthPanel(engine: host, state: host.synth1State, playback: host.playbackIndicators[0], initiallyScopeEnabled: true)
            .environmentObject(RackMIDILearnSession())
        let hosting = NSHostingView(rootView: root)
        let window = ScopeTestWindow(contentRect: NSRect(x: 0,y: 0,width: 1232,height: 216), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = hosting; window.orderFrontRegardless()
        defer { window.orderOut(nil); host.shutdown(); withExtendedLifetime(token) {} }
        hosting.layoutSubtreeIfNeeded()
        settleUI()
        let scope = try XCTUnwrap(findScope(in: hosting))
        XCTAssertTrue(scope.captureActive)
        host.controller.liveNoteOn(unit: 0, note: 48, velocity: 1)
        render(host, count: 2300)
        settleUI()
        XCTAssertTrue(scope.hasEnvelope)
        let previousRevision = scope.displayRevision
        let previousSource = host.synthScopeSource
        try host.reconfigure(sampleRate: 48000)
        XCTAssertFalse(previousSource === host.synthScopeSource)
        settleUI()
        XCTAssertTrue(scope === findScope(in: hosting), "A source swap retains the same native drawing view")
        XCTAssertTrue(scope.isConfigured(to: host.synthScopeSource), "Kernel publication must reach the mounted scope automatically")
        XCTAssertFalse(scope.hasEnvelope, "A replacement clears the stopped source's waveform")
        XCTAssertTrue(scope.captureActive)
        host.controller.liveNoteOn(unit: 0, note: 55, velocity: 1)
        render(host, count: 2600)
        settleUI()
        XCTAssertTrue(scope.hasEnvelope)
        XCTAssertGreaterThan(scope.displayRevision, previousRevision, "New frames must come from the replacement source")
        XCTAssertEqual(scope.timerCreationCount, 1)
        var hostNotifications = 0
        let hostToken = host.objectWillChange.sink { hostNotifications += 1 }
        for i in 0..<200 { host.synth1State.cutoff = Float(i)/200 }
        XCTAssertEqual(panelChanges, 0, "Kernel handoff and continuous controls stay outside the panel presentation observer")
        XCTAssertEqual(hostNotifications, 0, "Continuous knobs do not invalidate the observed scope host")
        withExtendedLifetime(hostToken) {}
    }
    func testMountedScopeSurvivesBackendRateChangesAndScrolling() throws {
        let host = AudioEngine(startDevice: false, startPolling: false)
        let hosting = NSHostingView(rootView: RackSynthPanel(engine: host, state: host.synth1State, playback: host.playbackIndicators[0], initiallyScopeEnabled: true).environmentObject(RackMIDILearnSession()))
        hosting.frame = NSRect(x: 0, y: 0, width: 1232, height: 216)
        let document = NSView(frame: NSRect(x: 0, y: 0, width: 1232, height: 800))
        document.addSubview(hosting)
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 1232, height: 216))
        scroll.documentView = document
        let window = ScopeTestWindow(contentRect: scroll.frame, styleMask: [.titled, .miniaturizable], backing: .buffered, defer: false)
        window.contentView = scroll; window.orderFrontRegardless()
        defer { window.orderOut(nil); host.shutdown() }
        hosting.layoutSubtreeIfNeeded(); settleUI()
        let scope = try XCTUnwrap(findScope(in: hosting))
        XCTAssertTrue(scope.captureActive)
        for backend in SoundEngineBackend.allCases {
            try host.selectBackend(backend); settleUI()
            XCTAssertTrue(scope.isConfigured(to: host.synthScopeSource))
            host.controller.liveNoteOn(unit: 0, note: 48, velocity: 1)
            render(host, count: 3000); settleUI()
            XCTAssertEqual(scope.hasEnvelope, backend == .cxxDirect)
        }
        try host.selectBackend(.cxxDirect); settleUI()
        for rate in [22050.0, 48000, 96000, 192000] {
            try host.reconfigure(sampleRate: rate); settleUI()
            XCTAssertTrue(scope.isConfigured(to: host.synthScopeSource))
            XCTAssertFalse(scope.hasEnvelope)
            host.controller.liveNoteOn(unit: 0, note: 48, velocity: 1)
            // Host offline rendering accepts arbitrary frame lengths through its adapter.
            for _ in 0..<10 { render(host, count: 1024) }
            settleUI(); XCTAssertTrue(scope.hasEnvelope)
        }
        scroll.contentView.scroll(to: NSPoint(x: 0, y: 500)); scroll.reflectScrolledClipView(scroll.contentView); settleUI()
        XCTAssertFalse(scope.captureActive)
        let reads = scope.readCount
        settleUI(); XCTAssertEqual(scope.readCount, reads)
        scroll.contentView.scroll(to: .zero); scroll.reflectScrolledClipView(scroll.contentView); settleUI()
        XCTAssertTrue(scope.captureActive)
        window.miniaturize(nil); settleUI()
        XCTAssertTrue(window.isMiniaturized)
        XCTAssertFalse(scope.captureActive)
        window.deminiaturize(nil); settleUI()
        XCTAssertFalse(window.isMiniaturized)
        XCTAssertTrue(scope.captureActive)
        XCTAssertEqual(scope.timerCreationCount, 1)
    }

    func testOccludedWindowStopsReadsAndResumesFreshFramesWithOneTimer() throws {
        let host = AudioEngine(startDevice: false, startPolling: false)
        let rect = NSRect(x: 120, y: 120, width: 320, height: 120)
        let window = ScopeTestWindow(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
        let cover = ScopeTestWindow(contentRect: rect.insetBy(dx: -30, dy: -30), styleMask: [.borderless], backing: .buffered, defer: false)
        window.hidesOnDeactivate = false; window.level = .floating; cover.level = NSWindow.Level(rawValue: window.level.rawValue + 1)
        cover.hidesOnDeactivate = false; cover.isOpaque = true; cover.backgroundColor = .black
        let view = NativeSynthScopeView(frame: NSRect(origin: .zero, size: rect.size))
        window.contentView = view; window.orderFrontRegardless()
        defer { view.disconnect(); cover.orderOut(nil); window.orderOut(nil); host.shutdown() }
        waitForUI { window.occlusionState.contains(.visible) }
        XCTAssertTrue(window.occlusionState.contains(.visible))
        view.configure(source: host.synthScopeSource, unit: 0, enabled: true)
        host.controller.liveNoteOn(unit: 0, note: 48, velocity: 1)
        render(host, count: 2300); view.poll(at: ProcessInfo.processInfo.systemUptime)
        XCTAssertTrue(view.hasEnvelope)
        cover.orderFrontRegardless(); window.setPresented(false)
        waitForUI { !window.occlusionState.contains(.visible) }
        XCTAssertTrue(window.isVisible, "Covered windows remain ordered onscreen")
        XCTAssertFalse(window.occlusionState.contains(.visible), "Exercise the window occlusion contract independently of isVisible")
        settleUI()
        XCTAssertFalse(view.captureActive)
        XCTAssertFalse(view.hasEnvelope)
        let reads = view.readCount
        render(host, count: 2300); settleUI(); settleUI()
        XCTAssertEqual(view.readCount, reads)
        cover.orderOut(nil); window.setPresented(true)
        waitForUI { window.occlusionState.contains(.visible) && view.captureActive }
        XCTAssertTrue(view.captureActive)
        XCTAssertFalse(view.hasEnvelope, "Occluded signal must not reappear")
        render(host, count: 2300); settleUI()
        XCTAssertTrue(view.hasEnvelope)
        XCTAssertGreaterThan(view.readCount, reads)
        XCTAssertEqual(view.timerCreationCount, 1)
    }
    func testAsymmetricNativeEnvelopeKeepsPositiveAboveAndNegativeBelowZero() throws {
        let host = AudioEngine(startDevice: false, startPolling: false)
        let reference = AudioEngine(startDevice: false, startPolling: false)
        let view = NativeSynthScopeView(frame: NSRect(x: 0, y: 0, width: 512, height: 120))
        let window = ScopeTestWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.hidesOnDeactivate = false; window.level = .floating; window.contentView = view; window.orderFrontRegardless()
        defer { view.disconnect(); window.orderOut(nil); host.shutdown(); reference.shutdown() }
        waitForUI { window.occlusionState.contains(.visible) }
        view.configure(source: host.synthScopeSource, unit: 0, enabled: true)
        reference.synthScopeSource.setScopeEnabled(unit: 0, enabled: true)
        // C3 includes both polarities inside the triggered 8 ms window.
        for engine in [host, reference] {
            engine.controller.liveNoteOn(unit: 0, note: 48, velocity: 1)
            render(engine, count: 1764)
        }
        var frame = RedbirdScopeFrame()
        XCTAssertTrue(reference.synthScopeSource.copyScope(unit: 0, into: &frame))
        view.poll(at: ProcessInfo.processInfo.systemUptime)
        XCTAssertTrue(view.hasEnvelope)
        XCTAssertFalse(view.isFlipped)
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        // Calibrate bitmap row orientation using an independent AppKit shape at
        // the literal above-zero position; bitmap row zero is not a view axis.
        let marker = PositiveMarkerView(frame: view.bounds)
        let calibration = try XCTUnwrap(marker.bitmapImageRepForCachingDisplay(in: marker.bounds))
        marker.cacheDisplay(in: marker.bounds, to: calibration)
        let aboveIsLowRow = (calibration.colorAt(x: calibration.pixelsWide / 2, y: calibration.pixelsHigh / 4)?.greenComponent ?? 0) > 0.5
        var positiveBuckets = 0, negativeBuckets = 0
        var positiveAbove = 0, positiveBelow = 0, negativeAbove = 0, negativeBelow = 0
        withUnsafeBytes(of: &frame) { bytes in
            let low = bytes.baseAddress!.advanced(by: MemoryLayout<RedbirdScopeFrame>.offset(of: \.minimum)!).assumingMemoryBound(to: Float.self)
            let high = bytes.baseAddress!.advanced(by: MemoryLayout<RedbirdScopeFrame>.offset(of: \.maximum)!).assumingMemoryBound(to: Float.self)
            for i in 1..<255 {
                let positive = low[i] > 0.04
                let negative = high[i] < -0.04
                guard positive || negative else { continue }
                let x = Int((Double(i) / 255 * Double(bitmap.pixelsWide - 1)).rounded())
                var above = 0, below = 0
                for dx in -1...1 { for y in 0..<bitmap.pixelsHigh {
                    guard let color = bitmap.colorAt(x: x + dx, y: y)?.usingColorSpace(.deviceRGB), color.greenComponent > 0.6, color.blueComponent > 0.5 else { continue }
                    let isAbove = (y < bitmap.pixelsHigh / 2) == aboveIsLowRow
                    if isAbove { above += 1 } else { below += 1 }
                } }
                if positive { positiveBuckets += 1; positiveAbove += above; positiveBelow += below }
                if negative { negativeBuckets += 1; negativeAbove += above; negativeBelow += below }
            }
        }
        XCTAssertGreaterThan(positiveAbove, positiveBelow, "Positive-only native envelope buckets must draw above zero")
        XCTAssertGreaterThan(negativeBelow, negativeAbove, "Negative-only native envelope buckets must draw below zero")
        XCTAssertGreaterThan(positiveBuckets, 0)
        XCTAssertGreaterThan(negativeBuckets, 0)
    }
    func testZoomedWaveformConnectsBucketsAndUsesVisibleVerticalRange() throws {
        let host = AudioEngine(startDevice: false, startPolling: false)
        let reference = AudioEngine(startDevice: false, startPolling: false)
        let view = NativeSynthScopeView(frame: NSRect(x: 0, y: 0, width: 1024, height: 160))
        let window = ScopeTestWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view; window.orderFrontRegardless()
        defer { view.disconnect(); window.orderOut(nil); host.shutdown(); reference.shutdown() }
        view.configure(source: host.synthScopeSource, unit: 0, enabled: true)
        reference.synthScopeSource.setScopeEnabled(unit: 0, enabled: true)
        for engine in [host, reference] {
            engine.controller.liveNoteOn(unit: 0, note: 48, velocity: 1)
            render(engine, count: 2300)
        }
        var frame = RedbirdScopeFrame()
        XCTAssertTrue(reference.synthScopeSource.copyScope(unit: 0, into: &frame))
        XCTAssertLessThan(frame.durationSeconds, 0.012, "Show individual cycles rather than a 40 ms band")
        view.poll(at: ProcessInfo.processInfo.systemUptime)
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        var columns = 0, minRow = bitmap.pixelsHigh, maxRow = 0
        for x in 0..<bitmap.pixelsWide {
            var found = false
            for y in 0..<bitmap.pixelsHigh {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                      color.greenComponent > 0.6, color.blueComponent > 0.5 else { continue }
                found = true; minRow = min(minRow, y); maxRow = max(maxRow, y)
            }
            if found { columns += 1 }
        }
        XCTAssertGreaterThan(Double(columns) / Double(bitmap.pixelsWide), 0.9,
                             "A continuous trace must fill gaps between the 256 buckets")
        var low: Float = 1, high: Float = -1
        withUnsafeBytes(of: &frame) { bytes in
            let minima = bytes.baseAddress!.advanced(by: MemoryLayout<RedbirdScopeFrame>.offset(of: \.minimum)!).assumingMemoryBound(to: Float.self)
            let maxima = bytes.baseAddress!.advanced(by: MemoryLayout<RedbirdScopeFrame>.offset(of: \.maximum)!).assumingMemoryBound(to: Float.self)
            for i in 0..<256 { low = min(low, minima[i]); high = max(high, maxima[i]) }
        }
        let expectedSpan = Double(min(1, high * 2) - max(-1, low * 2)) * Double(bitmap.pixelsHigh) * 0.45
        XCTAssertGreaterThan(Double(maxRow - minRow), expectedSpan * 0.85,
                             "Normal synth levels should use twice the previous vertical range")
    }

    private func waitForUI(_ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(3)
        while !condition() && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }
    private func findScope(in view: NSView) -> NativeSynthScopeView? {
        if let scope = view as? NativeSynthScopeView { return scope }
        return view.subviews.lazy.compactMap { self.findScope(in: $0) }.first
    }
    private func settleUI() { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
    private func render(_ host: AudioEngine, count: Int) {
        var left = [Float](repeating: 0, count: count), right = left
        host.renderOffline(frameCount: count, left: &left, right: &right)
    }

}

@MainActor private final class PositiveMarkerView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill(); bounds.fill()
        NSColor.green.setFill()
        NSRect(x: 0, y: bounds.height * 0.6, width: bounds.width, height: bounds.height * 0.3).fill()
    }
}

/// The XCTest process is not the active application and can be reported fully
/// occluded for its whole run. Model WindowServer's occlusion property and its
/// notification without activating this process over the user's audio session.
@MainActor private final class ScopeTestWindow: NSWindow {
    private var presented = true
    override var occlusionState: NSWindow.OcclusionState {
        presented && isVisible && !isMiniaturized ? [.visible] : []
    }
    func setPresented(_ presented: Bool) {
        self.presented = presented
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: self)
    }
}
