import XCTest
import Combine
import AppKit
import SwiftUI
import RedbirdCore
@testable import Redbird

@MainActor final class SynthPanelTests: XCTestCase {
    func testCatalogExposesUniqueControlsAndBindingsForBothUnits() {
        for unit in 0..<2 {
            for kind in SynthEngineKind.allCases {
                let state = TB303State(unitId: unit + 1)
                let controls = RackSynthCatalog.controls(kind: kind, unit: unit)
                XCTAssertEqual(controls.count, kind == .tb303 ? 6 : 12)
                XCTAssertEqual(Set(controls.map(\.id)).count, controls.count)
                for control in controls {
                    let previous = controls.map { state[keyPath: $0.path] }
                    var published: Float?
                    let token = state[keyPath: control.publisher].sink { published = $0 }
                    state.controlBinding(control.path).wrappedValue = 0.371
                    XCTAssertEqual(published, 0.371)
                    for (index, other) in controls.enumerated() where other.id != control.id {
                        XCTAssertEqual(state[keyPath: other.path], previous[index])
                    }
                    withExtendedLifetime(token) {}
                }
            }
        }
    }
    func testDSPFormattersAndWaveformAvailability() {
        for (value, expected) in [(Float(0), "1:1"), (0.125, "2:1"), (0.5, "5:1"), (0.875, "8:1"), (1, "8:1")] {
            XCTAssertEqual(RackSynthCatalog.formattedValue(kind: .fm2, parameter: .s1Shape, value: value), expected)
        }
        XCTAssertEqual(RackSynthCatalog.formattedValue(kind: .junoDCO, parameter: .s2Shape, value: 0), "10 %")
        XCTAssertEqual(RackSynthCatalog.formattedValue(kind: .junoDCO, parameter: .s2Shape, value: 1), "90 %")
        for kind in SynthEngineKind.allCases { XCTAssertEqual(RackSynthCatalog.hasWaveformSelector(kind: kind), kind == .tb303) }
    }
    func testPlaybackPresentationDoesNotPublishRenderCommandsOrChangeSound() {
        let state = TB303State()
        state.engineKind = .mini3
        state.currentPattern.engineOverride = .junoDCO
        state.selectedPatternInBank = 1
        state.currentPattern.engineOverride = .fm2
        let before = [state.tune,state.cutoff,state.resonance,state.envMod,state.decay,state.accent]
        var callbacks = 0
        state.onSelectionChanged = { callbacks += 1 }
        state.onPatternChanged = { _ in callbacks += 1 }
        state.onParameterChanged = { _ in callbacks += 1 }
        state.updateSynthPlayback(engine: .junoDCO, pattern: 0)
        XCTAssertEqual(state.effectiveEngineKind, .junoDCO)
        XCTAssertEqual(state.playingPatternIndex, 0)
        XCTAssertEqual(state.engineKind, .mini3)
        XCTAssertEqual(state.activeEngineText, "Aktiv: Juno DCO")
        XCTAssertEqual(state.pendingEngineText, "Vorgemerkt: A2 · FM 2")
        XCTAssertEqual([state.tune,state.cutoff,state.resonance,state.envMod,state.decay,state.accent], before)
        XCTAssertEqual(callbacks, 0)
        state.updateSynthPlayback(engine: .fm2, pattern: nil)
        XCTAssertNil(state.pendingEngineText)
    }
    func testAllEngineControlsKeepPanelObserverIsolated() {
        let state = TB303State()
        let panel = RackPresentationObserver.bass(state)
        var changes = 0
        let token = panel.objectWillChange.sink { changes += 1 }
        for i in 0..<200 {
            for control in RackSynthCatalog.controls(kind: .fm2, unit: 0) { state.controlBinding(control.path).wrappedValue = Float(i)/200 }
        }
        XCTAssertEqual(changes, 0)
        state.updateSynthPlayback(engine: .fm2, pattern: 0)
        XCTAssertGreaterThan(changes, 0)
        withExtendedLifetime(token) {}
    }
    func testFixedPanelHeightIncludesIndependentEditor() {
        XCTAssertEqual(RackDesignLayout.synthHeight, 188)
        XCTAssertEqual(RackDesignLayout.synthPanelHeight(expanded: true), 410)
        XCTAssertEqual(RackDesignLayout.synthPanelHeight(expanded: false), 216)
    }
    func testActualBound303LimitsPreserveTrackAndTelemetrySendsNoCommands() {
        let host = AudioEngine(startDevice: false, startPolling: false)
        defer { host.shutdown() }
        var settings = SettingsProfile()
        settings.bassRanges[1] = .init(minimum: 0.2, maximum: 0.3)
        host.applySettings(settings)
        host.synth1State.engineKind = .fm2
        host.synth1State.currentPattern.engineOverride = .tb303
        render(host)
        host.pollTelemetry()
        XCTAssertEqual(host.synth1State.effectiveEngineKind, .tb303)
        XCTAssertEqual(host.synth1State.engineKind, .fm2)
        host.synth1State.cutoff = 0.9
        XCTAssertEqual(host.synth1State.cutoff, 0.3)
        render(host) // Consume the intentional preceding cutoff edit.
        let revision = host.synthScopeSource.telemetry!.acceptedRevision
        for _ in 0..<10 { host.pollTelemetry() }
        render(host)
        XCTAssertEqual(host.synthScopeSource.telemetry!.acceptedRevision, revision)
        host.synth1State.currentPattern.engineOverride = nil
        render(host); host.pollTelemetry()
        XCTAssertEqual(host.synth1State.effectiveEngineKind, .fm2)
        host.synth1State.cutoff = 0.9
        XCTAssertEqual(host.synth1State.cutoff, 0.9)
    }
    func testSongAndPresetRestorePreserveModernValuesOutsideStale303Limits() throws {
        let source = AudioEngine(startDevice: false, startPolling: false)
        let target = AudioEngine(startDevice: false, startPolling: false)
        defer { source.shutdown(); target.shutdown() }
        source.synth1State.engineKind = .fm2
        render(source); source.pollTelemetry()
        source.synth1State.cutoff = 0.95
        var settings = SettingsProfile()
        settings.bassRanges[1] = .init(minimum: 0.2, maximum: 0.3)
        target.applySettings(settings)
        let preset = try source.instrumentPreset(unit: 0, name: "Modern")
        try target.restorePreset(.instrument(preset), unit: 0)
        XCTAssertEqual(target.synth1State.cutoff, 0.95)
        render(target); target.pollTelemetry()
        XCTAssertEqual(target.synth1State.effectiveEngineKind, .fm2)
        target.synth1State.engineKind = .tb303
        render(target); target.pollTelemetry()
        try target.restoreSong(source.songDocument(title: "Modern"))
        XCTAssertEqual(target.synth1State.cutoff, 0.95)
        render(target); target.pollTelemetry()
        XCTAssertEqual(target.synth1State.engineKind, .fm2)
        XCTAssertEqual(target.synth1State.effectiveEngineKind, .fm2)
        XCTAssertEqual(target.synth1State.cutoff, 0.95)
    }
    func testCatalogIDsMatchExistingSoundAndMIDILearnTargetsAcrossEngines() throws {
        let host = AudioEngine(startDevice: false, startPolling: false)
        defer { host.shutdown() }
        let bindings = host.parameterBindings() + host.synthParameterBindings()
        for (unit, state) in [host.synth1State, host.synth2State].enumerated() {
            let learn = RackMIDILearnSession()
            learn.onSelect = { _, _ in true }
            learn.toggle()
            for kind in SynthEngineKind.allCases {
                state.updateSynthPlayback(engine: kind, pattern: nil)
                for control in RackSynthCatalog.controls(kind: kind, unit: unit) {
                    state.controlBinding(control.path).wrappedValue = 0.417
                    XCTAssertEqual(try XCTUnwrap(bindings.first { $0.id == control.id }).read(), 0.417)
                    learn.select(control.id)
                    XCTAssertEqual(learn.selected, control.id)
                }
            }
        }
    }
    func testMountedTrackSelectorUpdatesTitleWithDiscreteEngineChanges() throws {
        let state = TB303State(unitId: 1)
        let view = NSHostingView(rootView: TrackSelectorFixture(state: state))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 230, height: 65), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = view; window.orderFront(nil)
        defer { window.orderOut(nil) }
        func pixels() throws -> Data {
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            view.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            return Data(bytes: try XCTUnwrap(bitmap.bitmapData), count: bitmap.bytesPerRow * bitmap.pixelsHigh)
        }
        let original = try pixels()
        state.engineKind = .junoDCO
        let juno = try pixels()
        XCTAssertNotEqual(juno, original, "Mounted track selector must repaint the changed engine title")
        state.engineKind = .wavetable
        XCTAssertNotEqual(try pixels(), juno)
        state.engineKind = .tb303
        XCTAssertEqual(try pixels(), original, "The original title must be restored")
    }
    private func render(_ host: AudioEngine) {
        var left = [Float](repeating: 0, count: 64), right = left
        host.renderOffline(frameCount: 64, left: &left, right: &right)
    }

}

@MainActor private struct TrackSelectorFixture: View {
    let state: TB303State
    @StateObject private var presentation: RackPresentationObserver
    init(state: TB303State) {
        self.state = state
        _presentation = StateObject(wrappedValue: RackPresentationObserver.bass(state))
    }
    var body: some View {
        let _ = presentation
        SynthEngineSelector(state: state, kind: state.engineKind, large: true)
    }
}
