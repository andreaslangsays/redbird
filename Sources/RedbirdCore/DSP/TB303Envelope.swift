import Foundation

/// Authentic Dual VCF/VCA Envelope Generator modeled after the Roland TB-303 circuit.
/// Normal notes follow the Decay knob for both filter sweep and volume sustain/tail.
/// Accented notes force a snappy punchy ~180ms decay with transient boost.
public final class TB303Envelope {
    private var sampleRate: Float = 44100.0
    
    // VCF Envelope state
    private var vcfLevel: Float = 0.0
    private var vcfAttackRate: Float = 0.0
    private var vcfDecayRate: Float = 0.0
    private var isVcfAttacking: Bool = false
    
    // VCA Envelope state
    private var vcaLevel: Float = 0.0
    private var vcaAttackRate: Float = 0.0
    private var vcaDecayRate: Float = 0.0
    private var vcaReleaseRate: Float = 0.0
    private var isVcaAttacking: Bool = false
    
    // Accent transient bump
    private var accentTransient: Float = 0.0
    private var accentTransientDecay: Float = 0.0
    
    // Parameters (normalized 0.0 to 1.0)
    public var decayParam: Float = 0.5 {
        didSet {
            recalculateCoefficients()
        }
    }
    public var isAccentedNote: Bool = false {
        didSet {
            recalculateCoefficients()
        }
    }
    public var gate: Bool = false {
        didSet {
            if gate && !oldValue {
                trigger()
            }
        }
    }
    
    public init(sampleRate: Float = 44100.0) {
        self.sampleRate = sampleRate
        recalculateCoefficients()
    }
    
    public func setSampleRate(_ rate: Float) {
        self.sampleRate = max(22050.0, rate)
        recalculateCoefficients()
    }
    
    public func recalculateCoefficients() {
        // Fast attack (~2ms for VCF, ~3ms for VCA)
        vcfAttackRate = 1.0 / (0.002 * sampleRate)
        vcaAttackRate = 1.0 / (0.003 * sampleRate)
        
        // VCF Decay: Normal vs Accented
        // Minimum decay: ~45ms (ultra-crispy acid pluck)
        // Maximum decay: ~2.5 seconds (long ringing resonant sweep)
        let decayCurve = pow(max(0.0, min(1.0, decayParam)), 1.30)
        let normalDecaySeconds = 0.045 + decayCurve * 2.45
        // Accented notes have a snappy envelope that scales with decay knob (~80ms to ~600ms)
        let accentedDecaySeconds = 0.080 + decayCurve * 0.52
        let vcfDecaySeconds = isAccentedNote ? accentedDecaySeconds : normalDecaySeconds
        vcfDecayRate = exp(-1.0 / (vcfDecaySeconds * sampleRate))
        
        // VCA Decay & Release:
        let normalVcaSeconds = 0.060 + decayCurve * 2.40
        let accentedVcaSeconds = 0.100 + decayCurve * 0.60
        let vcaDecaySeconds = isAccentedNote ? accentedVcaSeconds : normalVcaSeconds
        vcaDecayRate = exp(-1.0 / (vcaDecaySeconds * sampleRate))
        
        // When gate drops, release smoothly with the decay tail
        vcaReleaseRate = vcaDecayRate
        
        // Accent transient extra punch decay (~35ms)
        accentTransientDecay = exp(-1.0 / (0.035 * sampleRate))
    }
    
    public func trigger() {
        isVcfAttacking = true
        isVcaAttacking = true
        if isAccentedNote {
            accentTransient = 1.0
        }
        recalculateCoefficients()
    }
    
    public func retriggerLegato(accented: Bool) {
        // Legato slide notes: smooth transition without resetting envelope to 0
        isAccentedNote = accented
        if accented {
            accentTransient = 1.0
            isVcfAttacking = true
        }
        recalculateCoefficients()
    }
    
    @inline(__always)
    public func process() -> (vcfEnv: Float, vcaEnv: Float) {
        // VCF envelope processing
        if isVcfAttacking {
            vcfLevel += vcfAttackRate
            if vcfLevel >= 1.0 {
                vcfLevel = 1.0
                isVcfAttacking = false
            }
        } else {
            vcfLevel *= vcfDecayRate
        }
        
        // Accent transient
        accentTransient *= accentTransientDecay
        let totalVcfEnv = min(1.6, vcfLevel + (isAccentedNote ? accentTransient * 0.55 : 0.0))
        
        // VCA envelope processing
        if gate {
            if isVcaAttacking {
                vcaLevel += vcaAttackRate
                if vcaLevel >= 1.0 {
                    vcaLevel = 1.0
                    isVcaAttacking = false
                }
            } else {
                vcaLevel *= vcaDecayRate
            }
        } else {
            // Note released: continues decaying according to the decay parameter
            isVcaAttacking = false
            vcaLevel *= vcaReleaseRate
        }
        
        // VCA accent gain boost (+3.5 dB when accented)
        let vcaBoost: Float = isAccentedNote ? 1.45 : 1.0
        let totalVcaEnv = vcaLevel * vcaBoost
        
        return (vcfEnv: totalVcfEnv, vcaEnv: totalVcaEnv)
    }
}
