import AppKit
import SwiftUI
import XCTest
import RedbirdCore
@testable import Redbird

@MainActor final class PatternShiftLayoutTests: XCTestCase {
    func testShiftToolbarsRenderAtMinimumAndFullRackWidths() throws {
        let synth = TB303State(unitId: 1), a = TR808State(), b = TR909State()
        synth.engineKind = .junoDCO
        synth.currentPattern = TB303Pattern(freeNotes: [.init(id: 1, midiNote: 60, startBeat: 3.5, durationBeats: 0.5)])
        let playback = PlaybackIndicator()
        for width in [1072.0, 1476.0] {
            let editors: [(String, AnyView)] = [
                ("step", AnyView(PianoRollEditor(state: synth, playback: playback, audition: { _ in }))),
                ("free", AnyView(FreeSynthPianoRoll(state: synth, playback: playback, audition: { _ in }))),
                ("808", AnyView(DrumGridEditor(state808: a, playback: playback, audition: { _ in }))),
                ("909", AnyView(DrumGridEditor(state909: b, playback: playback, audition: { _ in })))
            ]
            for (name, editor) in editors {
                let host = NSHostingView(rootView: editor.frame(width: width, height: 312))
                let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: width, height: 312), styleMask: [.borderless], backing: .buffered, defer: false)
                window.contentView = host; window.orderBack(nil)
                defer { window.orderOut(nil) }
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                host.layoutSubtreeIfNeeded()
                let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                try png.write(to: URL(fileURLWithPath: "/tmp/redbird-shift-\(name)-\(Int(width)).png"))
                XCTAssertEqual(host.bounds.width, width, accuracy: 1)
            }
        }
    }
}
