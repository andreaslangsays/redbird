import XCTest
import RedbirdReferenceDSP
import RedbirdNativeEngine
@testable import RedbirdCore

final class PCFPreviewTests: XCTestCase {
    func testPreviewUsesBackendPatternPeriodsAndGrids() {
        for pattern in 0..<55 {
            let legacy = PCFPreview.make(backend: .legacy, pattern: pattern, bpm: 120, frequency: 0.2, amount: 0.8, decay: 0.5)
            XCTAssertEqual(legacy.durationBeats, 4)
            for backend in [SoundEngineBackend.cxxDirect, .nativeReference] {
                let preview = PCFPreview.make(backend: backend, pattern: pattern, bpm: 120, frequency: 0.2, amount: 0.8, decay: 0.5)
                XCTAssertEqual(preview.durationBeats, Double(OriginalPCFPatterns.periods[pattern]) * 4 / Double(OriginalPCFPatterns.grids[pattern]))
                XCTAssertEqual(preview.triggerBeats.count, (0..<Int(OriginalPCFPatterns.periods[pattern])).filter { OriginalPCFPatterns.cell(pattern: pattern, step: $0) > 0 }.count)
            }
        }
    }
    func testOriginalCutoffPreviewMatchesReferenceEnvelopeAndBackendAmountScale() {
        let reference = PCFPreview.make(backend: .nativeReference, pattern: 0, bpm: 120, frequency: 0.1, amount: 0.6, decay: 0.5)
        let native = PCFPreview.make(backend: .cxxDirect, pattern: 0, bpm: 120, frequency: 0.1, amount: 0.6, decay: 0.5)
        XCTAssertEqual(reference.points.first!.opening, 0.4, accuracy: 0.0001)
        XCTAssertEqual(native.points.first!.opening, 337.0 / 511, accuracy: 0.0001)
        var envelope = PCFEnvelope()
        var actual: Float = 0
        for _ in 0..<24000 { actual = envelope.advance(pattern: 0, tempo: 120, decay: 0.5, sampleRate: 48000) }
        let point = reference.points.min { abs($0.beat - 1) < abs($1.beat - 1) }!
        XCTAssertEqual(point.opening, Double(0.1 + actual * 0.6 * 0.5), accuracy: 0.0002)
    }
    func testNativeSlowAttackAndHoldEndpointMatchOriginalRules() {
        let shape = redbird_pcf_envelope_shape(11, 0.2, 1, 1)
        XCTAssertEqual(shape.baseOpening, 100.0 / 511, accuracy: 1e-7)
        XCTAssertEqual(shape.triggerAmount, 43.0 / 511, accuracy: 1e-7)
        XCTAssertEqual(shape.attackSeconds, -4 / (44100 * log(Double(Float(0.995)))), accuracy: 1e-9)
        XCTAssertTrue(shape.decaySeconds.isInfinite)
        let curve = PCFPreview.make(backend: .cxxDirect, pattern: 12, bpm: 120, frequency: 0.2, amount: 1, decay: 1)
        let boundary = curve.points.first { abs($0.beat - 0.25) < 1e-9 }!
        let justBefore = curve.points.last { $0.beat < 0.25 }!
        XCTAssertLessThan(abs(boundary.opening - justBefore.opening), 0.001)
        let later = curve.points.first { $0.beat >= 0.3 }!
        XCTAssertGreaterThan(later.opening, boundary.opening + 0.025)
    }

    func testNativePhysicalCutoffIsPreservedAboveNominalRate() {
        func curve(_ rate: Double) -> PCFPreview {
            PCFPreview.make(backend: .cxxDirect, pattern: 0, bpm: 120, frequency: 1, amount: 0, decay: 0.5, sampleRate: rate)
        }
        XCTAssertEqual(curve(44100).points, curve(96000).points)
        XCTAssertEqual(curve(44100).points, curve(192000).points)
        XCTAssertLessThan(curve(22050).points.first!.opening, curve(44100).points.first!.opening)
    }

    func testPreviewCarriesPreviousCycleDecayAndRespondsToControls() {
        func curve(bpm: Double = 120, frequency: Float = 0.1, amount: Float = 0.5, decay: Float = 0.5) -> PCFPreview {
            PCFPreview.make(backend: .legacy, pattern: 2, bpm: bpm, frequency: frequency, amount: amount, decay: decay)
        }
        XCTAssertGreaterThan(curve().points.first!.opening, 0.1)
        XCTAssertNotEqual(curve().points, curve(bpm: 60).points)
        XCTAssertNotEqual(curve().points, curve(frequency: 0.3).points)
        XCTAssertNotEqual(curve().points, curve(amount: 0).points)
        XCTAssertNotEqual(curve().points, curve(decay: 1).points)
        for backend in SoundEngineBackend.allCases {
            for value: Float in [0, 1] {
                let preview = PCFPreview.make(backend: backend, pattern: 54, bpm: 240, frequency: value, amount: value, decay: value)
                XCTAssertTrue(preview.points.allSatisfy { $0.opening.isFinite && (0...1).contains($0.opening) })
            }
        }
    }
}
