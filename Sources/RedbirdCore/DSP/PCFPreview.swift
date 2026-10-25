import Foundation
import RedbirdReferenceDSP

/// A steady repeating cutoff cycle, calculated on the UI thread, independent of
/// transport. Opening uses each backend's logarithmic cutoff control scale.
public struct PCFPreview: Equatable {
    public struct Point: Equatable {
        public let beat: Double
        public let opening: Double
    }
    public let durationBeats: Double
    public let triggerBeats: [Double]
    public let points: [Point]

    public static func make(configuration input: PCFConfiguration, bpm: Double, sampleRate: Double = 48000) -> PCFPreview {
        let c = input.isValid ? input : PCFConfiguration()
        let tempo = bpm.isFinite ? max(20,min(240,bpm)) : 120
        let rate = sampleRate.isFinite ? max(22050,sampleRate) : 48000
        let stepSeconds = 240 / tempo / Double(c.steps.count)
        let tau = PCFConfiguration.smoothingSeconds(c.smoothing)
        let decay = exp(-stepSeconds/tau)
        let targets = c.steps.indices.map { Double(c.opening(at: $0)) }
        var end = 0.0
        for target in targets { end = target + (end-target)*decay }
        var previous = end / (1-pow(decay,Double(targets.count)))
        let samples = max(4,512/targets.count)
        let physicalCap = min(Double(c.maximumOpening),log(rate*0.22/60)/log(200))
        var points: [Point] = []
        for (i,target) in targets.enumerated() {
            for sample in 0..<samples {
                let fraction = Double(sample)/Double(samples)
                let opening = target+(previous-target)*exp(-fraction*stepSeconds/tau)
                points.append(Point(beat: (Double(i)+fraction)*4/Double(targets.count), opening: max(0,min(physicalCap,opening))))
            }
            previous = target+(previous-target)*decay
        }
        points.append(Point(beat:4,opening:max(0,min(physicalCap,previous))))
        return PCFPreview(durationBeats:4,triggerBeats:targets.indices.map { Double($0)*4/Double(targets.count) },points:points)
    }

    public static func make(backend: SoundEngineBackend, pattern: Int, bpm: Double,
                            frequency: Float, amount: Float, decay: Float,
                            sampleRate: Double = 48000) -> PCFPreview {
        let pattern = max(0, min(54, pattern))
        let tempo = bpm.isFinite ? max(20, min(240, bpm)) : 120
        func normalized(_ value: Float) -> Float { value.isFinite ? max(0, min(1, value)) : 0 }
        let frequency = normalized(frequency), amount = normalized(amount), decay = normalized(decay)
        let rate = sampleRate.isFinite ? max(22050, sampleRate) : 48000
        let legacy = backend == .legacy
        let count = legacy ? 16 : Int(OriginalPCFPatterns.periods[pattern])
        let stepBeats = legacy ? 0.25 : 4 / Double(OriginalPCFPatterns.grids[pattern])
        let duration = Double(count) * stepBeats
        let tau = legacy ? PCFFilter.decaySeconds(decay) : PCFEnvelope.decaySeconds(decay)
        let triggers: [(beat: Double, level: Float)] = (0..<count).compactMap { step in
            let encoded = OriginalPCFPatterns.cell(pattern: pattern, step: step)
            let level = legacy ? PCFFilter.triggerValue(pattern: pattern, step: step) : Float(encoded & 0xfe) / 120
            let triggered = legacy ? level > 0.01 : encoded > 0
            return triggered ? (Double(step) * stepBeats, level) : nil
        }
        // Include both sides of every trigger so short periods and jumps remain
        // visible at rack width, as well as an even sampling of the decay curve.
        var times = (0...256).map { Double($0) * duration / 256 }
        for trigger in triggers {
            times.append(trigger.beat)
            if trigger.beat > 0 { times.append(trigger.beat - min(0.00001, stepBeats / 1000)) }
        }
        times = Array(Set(times)).sorted()
        let points = times.map { beat -> Point in
            var envelope: Float = 0
            // The previous cycle supplies the envelope before its first trigger.
            // Triggers reset (rather than accumulate) the actual DSP envelope.
            if let trigger = triggers.last(where: { $0.beat <= beat }) {
                envelope = trigger.level * Float(exp(-(beat - trigger.beat) * 60 / tempo / tau))
            } else if let trigger = triggers.last {
                envelope = trigger.level * Float(exp(-(beat + duration - trigger.beat) * 60 / tempo / tau))
            }
            let opening: Double
            if legacy {
                if envelope < 0.0001 { envelope = 0 }
                let hz = PCFFilter.cutoffHz(baseFreq: frequency, amount: amount, envelope: envelope, sampleRate: Float(rate))
                opening = log2(Double(hz) / 60) / 6.64
            } else {
                let cutoff = PCFEnvelope.cutoff(envelope: envelope, frequency: frequency, amount: amount,
                                                scale: backend == .nativeReference ? 0.5 : 1)
                // PatternFilter caps the physical cutoff at 0.22 * sample rate.
                opening = min(Double(cutoff), log(rate * 0.22 / 60) / log(200))
            }
            return Point(beat: beat, opening: max(0, min(1, opening)))
        }
        return PCFPreview(durationBeats: duration, triggerBeats: triggers.map(\.beat), points: points)
    }
}
