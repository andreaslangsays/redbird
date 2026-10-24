import Foundation

/// Real-time safe Pattern Controlled Filter (PCF) modeled after Redbird v2.0.1 (Manual p. 60-64).
/// Features a 2-pole stereo State Variable Filter (switchable Lowpass / Bandpass) modulated by
/// 55 rhythmic 16-step patterns with adjustable Frequency, Q (resonance), Amount, and Decay.
public final class PCFFilter {
    private var sampleRate: Float = 44100.0
    
    // Stereo State Variable Filter state
    private var lowL: Float = 0.0
    private var bandL: Float = 0.0
    private var lowR: Float = 0.0
    private var bandR: Float = 0.0
    
    // Pattern Envelope state
    private var env: Float = 0.0
    private var decayCoeff: Float = 0.999
    
    // 55 Factory rhythmic patterns (16 steps each, normalized intensity 0.0 .. 1.0)
    // Modeled after Redbird factory patterns (acid grooves, breaks, gates, polyrhythms)
    private static let factoryPatterns: [[Float]] = {
        var pats: [[Float]] = [
            // 0: All 16th steps accent
            [1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0],
            // 1: Straight 8ths
            [1.0, 0.0, 1.0, 0.0, 1.0, 0.0, 1.0, 0.0, 1.0, 0.0, 1.0, 0.0, 1.0, 0.0, 1.0, 0.0],
            // 2: Offbeat 8ths
            [0.0, 1.0, 0.0, 1.0, 0.0, 1.0, 0.0, 1.0, 0.0, 1.0, 0.0, 1.0, 0.0, 1.0, 0.0, 1.0],
            // 3: Quarter notes (four on the floor)
            [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0],
            // 4: Half notes
            [1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
            // 5: Iconic Syncopated Acid Groove (Manual default)
            [1.0, 0.0, 0.0, 1.0, 0.0, 1.0, 1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 1.0, 0.0, 1.0, 0.0],
            // 6: Tresillo 3-3-2 latin polyrhythm
            [1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 1.0, 0.0, 1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 1.0, 0.0],
            // 7: 16th Trance Gate A
            [1.0, 1.0, 0.0, 0.0, 1.0, 1.0, 0.0, 0.0, 1.0, 1.0, 0.0, 0.0, 1.0, 1.0, 0.0, 0.0],
            // 8: 16th Trance Gate B
            [1.0, 0.0, 1.0, 1.0, 0.0, 1.0, 0.0, 1.0, 1.0, 0.0, 1.0, 0.0, 1.0, 1.0, 0.0, 1.0],
            // 9: Funk Shuffle A
            [1.0, 0.0, 0.4, 0.0, 0.9, 0.0, 0.5, 0.0, 1.0, 0.0, 0.3, 0.0, 0.8, 0.0, 0.6, 0.0],
            // 10: Dynamic Ramp Up
            [0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1.0, 0.8, 0.6, 0.4, 0.3, 0.2, 0.1],
            // 11: Broken Beat
            [1.0, 0.0, 0.0, 0.8, 0.0, 0.0, 1.0, 0.0, 0.0, 0.7, 0.0, 0.9, 0.0, 0.0, 0.6, 0.0],
            // 12: Drum & Bass Roll
            [1.0, 0.0, 0.0, 0.0, 0.7, 0.0, 1.0, 0.0, 0.0, 0.5, 1.0, 0.0, 0.0, 0.8, 0.0, 0.0],
            // 13: Staccato bursts
            [1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0],
            // 14: Polyrhythmic 5-over-16
            [1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 0.0],
            // 15: Double taps
            [1.0, 0.8, 0.0, 0.0, 1.0, 0.8, 0.0, 0.0, 1.0, 0.8, 0.0, 0.0, 1.0, 0.8, 0.0, 0.0],
            // 16: Gallop
            [1.0, 0.0, 0.7, 1.0, 0.0, 0.7, 1.0, 0.0, 0.7, 1.0, 0.0, 0.7, 1.0, 0.0, 0.7, 0.0],
            // 17: Electro Syncopation
            [1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 1.0, 0.0, 0.0],
            // 18: Acid Bounce
            [0.8, 0.3, 1.0, 0.2, 0.7, 0.4, 0.9, 0.2, 0.8, 0.3, 1.0, 0.2, 0.7, 0.5, 0.9, 0.4],
            // 19: Minimal Click
            [1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.7, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
            // 20: Industrial stutter
            [1.0, 1.0, 1.0, 0.0, 1.0, 1.0, 0.0, 0.0, 1.0, 0.0, 1.0, 1.0, 1.0, 0.0, 0.0, 0.0]
        ]
        for p in 21...54 {
            let row: [Float] = (0..<16).map { s in
                let seed = Float((p * 7 + s * 13) % 17) / 17.0
                return seed > 0.45 ? ((seed - 0.45) / 0.55) : 0.0
            }
            pats.append(row)
        }
        return pats
    }()
    
    /// Shared with the static UI preview; no second copy of factory patterns.
    public static func triggerValue(pattern: Int, step: Int) -> Float {
        factoryPatterns[max(0, min(54, pattern))][((step % 16) + 16) % 16]
    }
    public static func decaySeconds(_ decay: Float) -> Double { 0.020 + Double(decay) * 0.780 }
    public static func cutoffHz(baseFreq: Float, amount: Float, envelope: Float, sampleRate: Float) -> Float {
        min(sampleRate * 0.42, 60 * pow(2, baseFreq * 6.64) * pow(2, amount * 4.8 * envelope))
    }

    public init(sampleRate: Float = 44100.0) {
        self.sampleRate = max(22050.0, sampleRate)
        _ = Self.factoryPatterns.count
        reset()
    }
    
    public func setSampleRate(_ rate: Float) {
        self.sampleRate = max(22050.0, rate)
        reset()
    }
    
    public func reset() {
        lowL = 0.0
        bandL = 0.0
        lowR = 0.0
        bandR = 0.0
        env = 0.0
    }
    
    /// Triggered on every 16th step tick by the sequencer clock
    public func triggerStep(stepIndex: Int, pattern: Int, amount: Float, decay: Float) {
        let triggerVal = Self.triggerValue(pattern: pattern, step: stepIndex)

        if triggerVal > 0.01 {
            env = triggerVal
        }
        
        // Decay time: 20ms (decay=0.0) to 800ms (decay=1.0)
        let decayTimeSec = Self.decaySeconds(decay)
        let c = Float(exp(-1.0 / (Double(sampleRate) * decayTimeSec)))
        decayCoeff = (c.isNaN || c.isInfinite) ? 0.999 : c
    }
    
    /// Real-time sample frame processing (Stereo)
    @inline(__always)
    public func process(
        left: Float,
        right: Float,
        isBP: Bool,
        baseFreq: Float,
        q: Float,
        amount: Float
    ) -> (left: Float, right: Float) {
        // Sanitize input
        let inL = (left.isNaN || left.isInfinite) ? 0.0 : max(-2.0, min(2.0, left))
        let inR = (right.isNaN || right.isInfinite) ? 0.0 : max(-2.0, min(2.0, right))
        
        // Decay envelope sample-by-sample
        env *= decayCoeff
        if env.isNaN || env < 0.0001 { env = 0.0 }
        
        let modulatedHz = Self.cutoffHz(baseFreq: baseFreq, amount: amount, envelope: env, sampleRate: sampleRate)

        // State Variable Filter coefficients
        // Warped frequency parameter f = 2 * sin(pi * fc / fs)
        let wc = Float.pi * modulatedHz / sampleRate
        let f = max(0.01, min(0.95, 2.0 * sin(wc)))
        // Q factor (damping: qDamp = 1.0 / Q)
        let qDamp = max(0.08, 1.0 - q * 0.92)
        
        // Left Channel SVF
        let hpL = inL - lowL - qDamp * bandL
        bandL += f * hpL
        lowL += f * bandL
        
        // Right Channel SVF
        let hpR = inR - lowR - qDamp * bandR
        bandR += f * hpR
        lowR += f * bandR
        
        // Prevent filter explosion / NaN propagation
        if bandL.isNaN || lowL.isNaN || bandL.isInfinite || lowL.isInfinite {
            bandL = 0.0
            lowL = 0.0
        } else {
            bandL = max(-4.0, min(4.0, bandL))
            lowL = max(-4.0, min(4.0, lowL))
        }
        
        if bandR.isNaN || lowR.isNaN || bandR.isInfinite || lowR.isInfinite {
            bandR = 0.0
            lowR = 0.0
        } else {
            bandR = max(-4.0, min(4.0, bandR))
            lowR = max(-4.0, min(4.0, lowR))
        }
        
        // Output selection: Bandpass with makeup gain vs Lowpass
        var outL = isBP ? (bandL * (1.2 + q * 0.8)) : lowL
        var outR = isBP ? (bandR * (1.2 + q * 0.8)) : lowR
        
        if outL.isNaN || outL.isInfinite { outL = 0.0 }
        if outR.isNaN || outR.isInfinite { outR = 0.0 }
        
        return (outL, outR)
    }
}
