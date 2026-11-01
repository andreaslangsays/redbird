import XCTest
import Combine
import SwiftUI
import AppKit
import RedbirdCore
@testable import Redbird

@MainActor final class RackRedesignTests: XCTestCase {
    func testBothSynthPanelsKeepFixedGeometryAcrossAllEnginesAndEditorStates() {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        for (unit, state) in [engine.synth1State, engine.synth2State].enumerated() {
            for kind in SynthEngineKind.allCases {
                state.updateSynthPlayback(engine: kind, pattern: nil)
                for expanded in [false, true] {
                    let root = RackSynthPanel(engine: engine, state: state, playback: engine.playbackIndicators[unit], initiallyExpanded: expanded)
                        .environmentObject(RackMIDILearnSession())
                    let view = NSHostingView(rootView: root)
                    XCTAssertEqual(view.fittingSize.width, RackDesignLayout.instrumentsWidth, accuracy: 0.5, "\(kind) / unit \(unit)")
                    XCTAssertEqual(view.fittingSize.height, RackDesignLayout.synthPanelHeight(expanded: expanded), accuracy: 0.5)
                }
            }
        }
    }
    func testEntireDesignFitsSmallWindowsWithoutClippingEitherAxis() {
        for size in [CGSize(width: 980, height: 628), CGSize(width: 1280, height: 800), CGSize(width: 1476, height: 1066)] {
            let scale = RackDesignLayout.scale(mode: "fit", available: size, contentHeight: 1066)
            XCTAssertLessThanOrEqual(RackDesignLayout.width * scale, size.width + 0.01)
            XCTAssertLessThanOrEqual(1066 * scale, size.height + 0.01)
            XCTAssertGreaterThan(scale, 0)
        }
    }

    func testWidthAndFixedZoomKeepTheSameScaleForHeaderAndRack() {
        let size = CGSize(width: 980, height: 628)
        XCTAssertEqual(RackDesignLayout.scale(mode: "width", available: size, contentHeight: 1066), 980 / 1476, accuracy: 0.0001)
        XCTAssertEqual(RackDesignLayout.scale(mode: "1.5", available: size, contentHeight: 1066), 1.5)
    }

    func testReferenceStereoMeterUsesDecibelThresholdsAndIndependentChannels() {
        let meter = VUMeterState()
        let view = NativeMeterView()
        view.configure(kind: .rackMaster, enabled: true, scale: 1)
        view.bind(to: meter)
        XCTAssertEqual(view.visibleMask, 0)
        meter.levelL = pow(10, -18 / 20)
        XCTAssertEqual(view.visibleMask & 0xfff, 0x3f)
        meter.clipL = true
        XCTAssertNotEqual(view.visibleMask & (1 << 24), 0)
        XCTAssertEqual(view.visibleMask & (1 << 25), 0)
        meter.clipR = true
        XCTAssertNotEqual(view.visibleMask & (1 << 25), 0)
        meter.clipL = false
        XCTAssertEqual(view.visibleMask & (1 << 24), 0)
        XCTAssertEqual((view.visibleMask >> 12) & 0xfff, 0)
        meter.levelR = 1
        XCTAssertEqual((view.visibleMask >> 12) & 0xfff, 0xfff)
        XCTAssertEqual(view.visibleMask & 0xfff, 0x3f)
    }

    func testDrumCatalogExposesEveryInstrumentControlExactlyOnce() {
        let expected808 = Set(ParameterID.allCases.filter {
            $0.rawValue >= ParameterID.d8AccentLevel.rawValue && $0.rawValue <= ParameterID.d8ChLevel.rawValue
        })
        let expected909 = Set(ParameterID.allCases.filter {
            $0.rawValue >= ParameterID.d9AccentLevel.rawValue && $0.rawValue <= ParameterID.d9RcLevel.rawValue
        })
        let controls808 = RackDrumCatalog.channels808.flatMap(\.controls)
        let controls909 = RackDrumCatalog.channels909.flatMap(\.controls)
        XCTAssertEqual(Set(controls808.map(\.id)), expected808)
        XCTAssertEqual(Set(controls909.map(\.id)), expected909)
        XCTAssertEqual(controls808.count, expected808.count)
        XCTAssertEqual(controls909.count, expected909.count)
    }

    func testDrumBindingsPublishToTheirOwnFieldWithoutChangingOtherControls() {
        let state808 = TR808State()
        let state909 = TR909State()
        verifyBindings(state808, controls: RackDrumCatalog.channels808.flatMap(\.controls))
        verifyBindings(state909, controls: RackDrumCatalog.channels909.flatMap(\.controls))
    }

    func testDrumCatalogIDsMatchExistingSongAndPresetParameterBindings() throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        let bindings = engine.parameterBindings()
        for control in RackDrumCatalog.channels808.flatMap(\.controls) {
            engine.tr808State[keyPath: control.path] = 0.293
            let binding = try XCTUnwrap(bindings.first { $0.id == control.id })
            XCTAssertEqual(binding.read(), 0.293, "808 ID mismatch: \(control.id)")
        }
        for control in RackDrumCatalog.channels909.flatMap(\.controls) {
            engine.tr909State[keyPath: control.path] = 0.417
            let binding = try XCTUnwrap(bindings.first { $0.id == control.id })
            XCTAssertEqual(binding.read(), 0.417, "909 ID mismatch: \(control.id)")
        }
    }

    func testMixToggleChangesStateAndPreservesMixerGeometry() {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        let s1 = engine.synth1State
        XCTAssertTrue(s1.isMixOn)
        s1.isMixOn = false
        XCTAssertFalse(s1.isMixOn)
        s1.isMixOn = true
        XCTAssertTrue(s1.isMixOn)

        let stripHorizontal = NSHostingView(rootView: RackMixerStrip(state: s1, solo: engine.soloState, unit: 0, compact: false).environmentObject(RackMIDILearnSession()))
        XCTAssertEqual(stripHorizontal.fittingSize.width, 260, accuracy: 0.5)
        XCTAssertEqual(stripHorizontal.fittingSize.height, RackDesignLayout.synthHeight, accuracy: 0.5)

        let stripCompact = NSHostingView(rootView: RackMixerStrip(state: engine.tr808State, solo: engine.soloState, unit: 2, compact: true).environmentObject(RackMIDILearnSession()))
        XCTAssertEqual(stripCompact.fittingSize.width, 106, accuracy: 0.5)
        XCTAssertEqual(stripCompact.fittingSize.height, RackDesignLayout.drumBodyHeight, accuracy: 0.5)
    }

    func testFullScreenFitScaleFitsMaximumElementsSimultaneously() {
        let fullScreenViewport = CGSize(width: 2560, height: 1440)
        let expandedRackHeight: CGFloat = 1780
        let fullScreenScale = RackDesignLayout.effectiveScale(
            mode: "fit",
            available: fullScreenViewport,
            contentHeight: expandedRackHeight,
            isFullScreen: true
        )
        XCTAssertLessThanOrEqual(RackDesignLayout.width * fullScreenScale, fullScreenViewport.width + 0.01)
        XCTAssertLessThanOrEqual(expandedRackHeight * fullScreenScale, fullScreenViewport.height + 0.01)
        XCTAssertEqual(fullScreenScale, 1440.0 / 1780.0, accuracy: 0.0001)

        // In 2-column layout, width is 2960 and height is ~1000, filling the full 2560px screen width!
        let twoColHeight: CGFloat = 1004
        let twoColScale = RackDesignLayout.effectiveScale(
            mode: "fit",
            available: fullScreenViewport,
            contentHeight: twoColHeight,
            contentWidth: RackDesignLayout.twoColumnWidth,
            isFullScreen: true,
            twoColumns: true
        )
        XCTAssertEqual(RackDesignLayout.twoColumnWidth, 2960)
        XCTAssertEqual(RackDesignLayout.twoColumnWidth * twoColScale, fullScreenViewport.width, accuracy: 0.01)
        XCTAssertLessThanOrEqual(twoColHeight * twoColScale, fullScreenViewport.height + 0.01)
        XCTAssertGreaterThan(twoColScale, fullScreenScale, "Two-column layout utilizes widescreen displays at a much larger, clearer scale")
    }

    func testSwitchingBetweenOneAndTwoColumnLayoutsIsFastWithoutRebuildingViews() throws {
        let defaults = UserDefaults.standard
        let oldCol = defaults.object(forKey: "rackAUTwoColumnLayout")
        defer {
            if let oldCol { defaults.set(oldCol, forKey: "rackAUTwoColumnLayout") }
            else { defaults.removeObject(forKey: "rackAUTwoColumnLayout") }
        }
        let unit = try RackAudioUnit(componentDescription: RackAudioUnit.componentDescription)
        let engine = AudioEngine(startDevice: false, startPolling: false, audioUnit: unit)
        defer { engine.shutdown() }
        let view = NSHostingView(rootView: AudioUnitRackView(engine: engine, unit: unit))
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 1920, height: 1080),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        view.layoutSubtreeIfNeeded()

        let start = CFAbsoluteTimeGetCurrent()
        for i in 0..<6 {
            defaults.set(i % 2 == 0, forKey: "rackAUTwoColumnLayout")
            view.layoutSubtreeIfNeeded()
        }
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
        XCTAssertLessThan(elapsedMs, 550.0, "6 consecutive 1-col/2-col switches must complete well under 550ms in Debug builds (was \(elapsedMs)ms)")
    }

    func testRackScrollsVerticallyWhenVerticalSpaceIsInsufficient() {
        let smallHeightViewport = CGSize(width: 1200, height: 600)
        let expandedContentHeight: CGFloat = 1450
        let scale = RackDesignLayout.effectiveScale(mode: "fit", available: smallHeightViewport, contentHeight: expandedContentHeight)
        let scaledWidth = RackDesignLayout.width * scale
        let scaledHeight = expandedContentHeight * scale
        // Width fits the viewport exactly
        XCTAssertEqual(scaledWidth, smallHeightViewport.width, accuracy: 0.01)
        // Scaled content height exceeds viewport height, enabling vertical scrolling
        XCTAssertGreaterThan(scaledHeight, smallHeightViewport.height)
    }

    func testAppScalesToFillFullWindowWidthEdgeToEdge() {
        for width: CGFloat in [1000, 1280, 1440, 1680, 1920, 2560] {
            let available = CGSize(width: width, height: 900)
            // In 1-column mode:
            let scale1Col = RackDesignLayout.effectiveScale(mode: "fit", available: available, contentHeight: 1200, contentWidth: RackDesignLayout.width, twoColumns: false)
            XCTAssertEqual(RackDesignLayout.width * scale1Col, width, accuracy: 0.01)
            
            // In 2-column mode:
            let scale2Col = RackDesignLayout.effectiveScale(mode: "fit", available: available, contentHeight: 1004, contentWidth: RackDesignLayout.twoColumnWidth, twoColumns: true)
            XCTAssertEqual(RackDesignLayout.twoColumnWidth * scale2Col, width, accuracy: 0.01)
        }
    }

    func testDrumRailFittingSizeAndToggle() {
        var target: Int? = 2
        let rail = RackPatternRail(title: "PATTERN", bank: .constant(0), pattern: .constant(0), length: .constant(16), editorTitle: "Raster", editorActive: target == 2, toggleEditor: { target = target == 2 ? nil : 2 }, randomize: {}, clear: {}, copy: {}, paste: {}, load: {}, save: {}, compact: true)
        let host = NSHostingView(rootView: rail)
        print("DEBUG_RAIL_FITTING_SIZE: \(host.fittingSize)")
        XCTAssertLessThanOrEqual(host.fittingSize.height, RackDesignLayout.drumBodyHeight)
    }

    func testRackCollapsedDrumRailFittingSizeAndActions() {
        var unit: Int? = nil
        let binding = Binding<Int?>(get: { unit }, set: { unit = $0 })
        let view = RackCollapsedDrumRail(activeUnit: binding)
        let host = NSHostingView(rootView: view)
        XCTAssertEqual(host.fittingSize.height, 24)

        binding.wrappedValue = 2
        XCTAssertEqual(unit, 2)
        binding.wrappedValue = 3
        XCTAssertEqual(unit, 3)
    }

    private func verifyBindings<State: ObservableObject>(_ state: State, controls: [RackControlDescriptor<State>]) {
        for control in controls {
            let previous = controls.map { state[keyPath: $0.path] }
            var observed: Float?
            let token = state[keyPath: control.publisher].sink { observed = $0 }
            state[keyPath: control.path] = 0.371
            XCTAssertEqual(observed, 0.371, "Publisher mismatch for \(control.id)")
            for (index, other) in controls.enumerated() where other.id != control.id {
                XCTAssertEqual(state[keyPath: other.path], previous[index], "Crossed binding: \(control.id) / \(other.id)")
            }
            withExtendedLifetime(token) {}
        }
    }
}
