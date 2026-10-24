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
        XCTAssertEqual(stripCompact.fittingSize.height, 226, accuracy: 0.5)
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
