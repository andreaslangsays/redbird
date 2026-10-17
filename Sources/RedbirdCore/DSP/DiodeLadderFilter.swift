import Foundation

/// 4-pole (24dB/oct) Resonant Diode Ladder Filter modeled after the Roland TB-303 VCF.
/// Features non-linear saturation on stages and feedback to reproduce the iconic acid squelch.
public final class DiodeLadderFilter {
    private var sampleRate: Float = 44100.0
    
    // Filter pole internal states (4 cascaded 1-pole lowpass stages)
    private var s1: Float = 0.0
    private var s2: Float = 0.0
    private var s3: Float = 0.0
    private var s4: Float = 0.0
    
    // Filter controls
    public var cutoff: Float = 1000.0 // 200 Hz to 12000 Hz
    public var resonance: Float = 0.5 // 0.0 to 1.0 (approaching self-oscillation)
    
    public init(sampleRate: Float = 44100.0) {
        self.sampleRate = sampleRate
    }
    
    public func setSampleRate(_ rate: Float) {
        self.sampleRate = max(22050.0, rate)
        reset()
    }
    
    public func reset() {
        s1 = 0.0
        s2 = 0.0
        s3 = 0.0
        s4 = 0.0
    }
    
    // Fast polynomial tanh approximation for warm saturation
    @inline(__always)
    private func softSaturate(_ x: Float) -> Float {
        if x.isNaN || x.isInfinite { return 0.0 }
        let xClamped = max(-3.0, min(3.0, x))
        // 5th order polynomial tanh approx: x * (27 + x^2) / (27 + 9 * x^2)
        let x2 = xClamped * xClamped
        return xClamped * (27.0 + x2) / (27.0 + 9.0 * x2)
    }
    
    @inline(__always)
    public func processSample(_ input: Float) -> Float {
        let cleanInput = (input.isNaN || input.isInfinite) ? 0.0 : max(-3.0, min(3.0, input))
        
        // Clamp cutoff to safe bounds below Nyquist
        let clampedCutoff = max(100.0, min(sampleRate * 0.42, cutoff))
        
        // Calculate filter tuning parameter g
        let wc = 2.0 * Float.pi * clampedCutoff / sampleRate
        let g = min(0.95, wc * (1.0 - 0.15 * wc)) // warped integrator coefficient
        
        // Resonance feedback gain (scaled so ~0.95 enters self-oscillation)
        let k = resonance * 4.2
        
        // Non-linear feedback loop with soft clipping
        let feedback = softSaturate(s4)
        let u = softSaturate(cleanInput - k * feedback)
        
        // 4 cascaded lowpass filter stages with stage-to-stage non-linear drive
        let out1 = s1 + g * (u - softSaturate(s1))
        s1 = out1
        
        let out2 = s2 + g * (softSaturate(out1) - softSaturate(s2))
        s2 = out2
        
        let out3 = s3 + g * (softSaturate(out2) - softSaturate(s3))
        s3 = out3
        
        let out4 = s4 + g * (softSaturate(out3) - softSaturate(s4))
        s4 = out4
        
        if s4.isNaN || s4.isInfinite {
            reset()
            return 0.0
        }
        
        // TB-303 diode ladder highpass coupling & output makeup
        let output = out4 * (1.0 + resonance * 0.5)
        if output.isNaN || output.isInfinite { return 0.0 }
        return output
    }
}
