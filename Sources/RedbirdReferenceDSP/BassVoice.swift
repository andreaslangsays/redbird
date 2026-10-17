import Foundation

/// Modern TPT ladder implementation. Original 303 equations remain pending differential calibration.
struct LadderFilter {
    var s1: Double = 0, s2: Double = 0, s3: Double = 0, s4: Double = 0
    var g: Double = 0.1, lastCutoff: Double = -1
    mutating func process(_ input: Double, cutoff: Double, resonance: Double, sampleRate: Double) -> Double {
        if abs(cutoff-lastCutoff) > 0.5 {
            let t = tan(.pi * max(30, min(sampleRate*0.2,cutoff)) / sampleRate)
            g = t/(1+t); lastCutoff = cutoff
        }
        let g2 = g*g, g3 = g2*g, g4 = g3*g
        let memory = (1-g) * (g3*s1 + g2*s2 + g*s3 + s4)
        let drive = (input - resonance*3.9*memory)/(1+resonance*3.9*g4)
        let u = drive/(1+abs(drive)*0.15)
        let a = (u-s1)*g; let y1 = a+s1; s1 = y1+a
        let b = (y1-s2)*g; let y2 = b+s2; s2 = y2+b
        let c = (y2-s3)*g; let y3 = c+s3; s3 = y3+c
        let d = (y3-s4)*g; let y4 = d+s4; s4 = y4+d
        if !y4.isFinite { self = LadderFilter(); return 0 }
        return y4
    }
}
public struct BassVoice {
    public private(set) var phase: Double = 0
    public private(set) var envelope: Float = 0
    public private(set) var gated = false
    public var pitchBend: Float = 0
    private let sampleRate: Double
    private var filter = LadderFilter()
    private var note: UInt8 = 36
    private var frequency: Double = 65.406, targetFrequency: Double = 65.406
    private var velocity: Float = 0, accented = false, sliding = false, pausedSlide = false
    private var lastTune: Float = -1, lastBend: Float = -2, lastDecay: Float = -1
    private var envelopeDecay: Float = 1, filterEnvelope: Double = 0, filterDecay: Double = 1
    private let glide: Double, release: Float
    private var controlCounter = 0, cutoffHz: Double = 500
    private var lastCutoff: Float = .nan, baseCutoff: Double = 0
    internal private(set) var cutoffCoefficientUpdateCount: UInt64 = 0
    public init(sampleRate: Double) {
        self.sampleRate = sampleRate
        glide = exp(-1/(sampleRate*0.06)); release = Float(exp(-1/(sampleRate*0.006)))
    }
    public mutating func noteOn(note: UInt8, velocity: Float, accent: Bool, slide: Bool) {
        self.note = note; self.velocity = max(0,min(1,velocity)); accented = accent
        sliding = pausedSlide || (slide && gated)
        if !sliding || pausedSlide { envelope = 1; filterEnvelope = 1 }
        pausedSlide = false
        gated = true; lastTune = -1
    }
    /// Silent step records its pitch; the following note retriggers and glides from it.
    public mutating func pauseWithSlide(note: UInt8) {
        self.note=note
        let tune = lastTune >= 0 ? lastTune : 0.5
        frequency=min(sampleRate*0.2,440*pow(2,(Double(note)-69+Double((tune-0.5)*24+pitchBend*2))/12))
        targetFrequency=frequency; envelope=0; filterEnvelope=0; gated=false; sliding=false; pausedSlide=true; lastTune = -1
    }
    public mutating func noteOff(note: UInt8? = nil) {
        if note == nil || note == self.note { gated = false; pausedSlide=false }
    }
    public mutating func reset() {
        phase = 0; envelope = 0; filterEnvelope = 0; gated = false; filter = LadderFilter(); pitchBend = 0; pausedSlide=false
    }
    @inline(__always) private func blep(_ t: Double, _ dt: Double) -> Double {
        if t < dt { let x=t/dt; return x+x-x*x-1 }
        if t > 1-dt { let x=(t-1)/dt; return x*x+x+x+1 }
        return 0
    }
    public mutating func render(cutoff: Float, resonance: Float, envMod: Float, decay: Float, accentAmount: Float, waveform: Bool, tune: Float) -> Float {
        guard envelope > 0.000001 else { return 0 }
        if tune != lastTune || pitchBend != lastBend {
            targetFrequency = min(sampleRate*0.2,440*pow(2,(Double(note)-69+Double((tune-0.5)*24+pitchBend*2))/12))
            if !sliding { frequency = targetFrequency }
            lastTune = tune; lastBend = pitchBend
        }
        if decay != lastDecay {
            envelopeDecay = Float(exp(-1/(sampleRate*(0.18+Double(decay)*1.6))))
            filterDecay = exp(-1/(sampleRate*(0.04+Double(decay)*0.8))); lastDecay = decay
        }
        if sliding { frequency = targetFrequency + glide*(frequency-targetFrequency) }
        let dt = frequency/sampleRate
        var oscillator: Double
        if waveform {
            let shifted = phase < 0.5 ? phase+0.5 : phase-0.5
            oscillator = (phase < 0.5 ? 1 : -1)+blep(phase,dt)-blep(shifted,dt)
        } else { oscillator = 2*phase-1-blep(phase,dt) }
        phase += dt; if phase >= 1 { phase -= 1 }
        if controlCounter == 0 {
            if cutoff != lastCutoff {
                baseCutoff=55*pow(200,Double(cutoff));lastCutoff=cutoff;cutoffCoefficientUpdateCount &+= 1
            }
            cutoffHz = baseCutoff + filterEnvelope*Double(envMod)*7000*(accented ? 1+Double(accentAmount)*0.8 : 1)
        }
        controlCounter = (controlCounter+1)&15
        let filtered = filter.process(oscillator*0.65,cutoff: cutoffHz,resonance: Double(resonance),sampleRate: sampleRate)
        let result = Float(filtered)*envelope*velocity*(accented ? 1+accentAmount*0.5 : 1)
        envelope *= gated ? envelopeDecay : release; filterEnvelope *= filterDecay
        return result.isFinite ? result : 0
    }
}
