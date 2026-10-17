import Foundation

/// Audio-owned quarter-note time. No host timer participates in scheduling.
struct SynthPatternClock {
    private(set) var transportBeat: Double = 0
    mutating func reset() { transportBeat = 0 }
    mutating func advance(samples: Int, bpm: Double, sampleRate: Double) {
        transportBeat += Double(samples) * bpm / (60 * sampleRate)
    }
    /// Existing native step convention: the interval following tick zero is long.
    static func warped(_ beat: Double, shuffle: Float) -> Double {
        let pair = floor(beat * 2), phase = beat - pair * 0.5
        let swing = Double(shuffle) * 0.33
        return pair * 0.5 + (phase <= 0.25 ? phase * (1 + swing) : 0.25 * (1 + swing) + (phase - 0.25) * (1 - swing))
    }
    func musicalBeat(shuffle: Float) -> Double {
        let pair = floor(transportBeat * 2), phase = transportBeat - pair * 0.5
        let swing = Double(shuffle) * 0.33, midpoint = 0.25 * (1 + swing)
        return pair * 0.5 + (phase <= midpoint ? phase / (1 + swing) : 0.25 + (phase - midpoint) / (1 - swing))
    }
    func samplesUntil(beat: Double, bpm: Double, sampleRate: Double, shuffle: Float) -> Int {
        // Tolerance only absorbs accumulated Double error at integer boundaries.
        max(0, Int(ceil((Self.warped(beat, shuffle: shuffle) - transportBeat) * 60 * sampleRate / bpm - 0.000001)))
    }
}
