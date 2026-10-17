import Foundation
import RealtimeSupport

/// Real-time safe DSP voice for drum sample playback
public struct DrumVoice {
    public var isActive: Bool = false
    public var samplePtr: UnsafePointer<Float>? = nil
    public var sampleCount: Int = 0
    public var playbackPos: Double = 0.0
    public var playbackRate: Double = 1.0
    public var gain: Float = 0.0
    public var decayRate: Float = 1.0
    public var currentEnv: Float = 1.0
    public var lpState: Float = 0.0
    public var lpCoeff: Float = 1.0
    public var isChoked: Bool = false
    
    public init() {}
    
    public mutating func trigger(
        ptr: UnsafePointer<Float>,
        count: Int,
        rate: Double,
        velocity: Float,
        decay: Float,
        tone: Float = 1.0
    ) {
        self.samplePtr = ptr
        self.sampleCount = count
        self.playbackPos = 0.0
        self.playbackRate = max(0.2, min(4.0, rate))
        self.gain = velocity
        self.currentEnv = 1.0
        self.decayRate = max(0.990, min(1.0, decay))
        self.lpState = 0.0
        self.lpCoeff = max(0.05, min(1.0, tone))
        self.isChoked = false
        self.isActive = true
    }
    
    public mutating func choke() {
        self.isChoked = true
    }
    
    public mutating func renderSample() -> Float {
        guard isActive, let ptr = samplePtr else { return 0.0 }
        
        let idx = Int(playbackPos)
        if idx >= sampleCount - 1 {
            isActive = false
            return 0.0
        }
        
        let frac = Float(playbackPos - Double(idx))
        let s0 = ptr[idx]
        let s1 = ptr[idx + 1]
        var s = s0 + frac * (s1 - s0)
        
        // Lowpass tone filter
        if lpCoeff < 0.999 {
            lpState += lpCoeff * (s - lpState)
            s = lpState
        }
        
        // Decay envelope
        s *= (currentEnv * gain)
        currentEnv *= decayRate
        
        if isChoked {
            currentEnv *= 0.85 // rapid fade out
            if currentEnv < 0.001 {
                isActive = false
            }
        } else if currentEnv < 0.0005 {
            isActive = false
        }
        
        playbackPos += playbackRate
        if s.isNaN || s.isInfinite { s = 0.0 }
        return s
    }
}

/// Prepared sample-based TR-808 Drum Synthesizer
public final class TR808Synthesizer {
    private var sampleRate: Double = 44100.0
    
    // Fixed Voice Pool (Real-time thread safety, no allocations)
    // 2 voices per instrument to allow cymbal / open hat overlap tails
    private let sampleLibrary: PreparedSampleLibrary
    private let sampleTable: UnsafePointer<PreparedSample>
    @inline(__always) private func sample(id: Int) -> PreparedSample? {
        guard id >= 1000 && id <= 1045 else { return nil }
        return sampleTable[id - 1000]
    }
    private let voices: UnsafeMutableBufferPointer<DrumVoice>
    private let maxVoices = 24
    
    // Instrument parameters
    public var accentLevel: Float = 0.58
    
    public var bdTone: Float = 0.88
    public var bdDecay: Float = 0.55
    public var bdLevel: Float = 0.85
    
    public var sdTune: Float = 0.74
    public var sdSnappy: Float = 0.55
    public var sdLevel: Float = 0.80
    
    public var ltTune: Float = 0.75
    public var ltLevel: Float = 0.70
    public var ltIsConga: Bool = false
    
    public var mtTune: Float = 0.75
    public var mtLevel: Float = 0.70
    public var mtIsConga: Bool = false
    
    public var htTune: Float = 0.75
    public var htLevel: Float = 0.70
    public var htIsConga: Bool = false
    
    public var rsLevel: Float = 0.75
    public var rsIsClaves: Bool = false
    
    public var cpLevel: Float = 0.75
    public var cpIsMaracas: Bool = false
    
    public var cbLevel: Float = 0.70
    
    public var cyTone: Float = 0.70
    public var cyDecay: Float = 0.55
    public var cyLevel: Float = 0.70
    
    public var ohDecay: Float = 0.65
    public var ohLevel: Float = 0.75
    
    public var chLevel: Float = 0.75
    
    // Mixer Strip
    public var volume: Float = 0.80
    public var pan: Float = 0.0 // -1.0 .. +1.0
    public var delaySend: Float = 0.0
    public var isMuted: Bool = false
    
    public init(sampleRate: Double = 44100.0, samples: PreparedSampleLibrary) {
        self.sampleLibrary = samples
        self.sampleTable = samples.entries
        self.sampleRate = sampleRate
        let voiceMemory = UnsafeMutablePointer<DrumVoice>.allocate(capacity: 24)
        voiceMemory.initialize(repeating: DrumVoice(), count: 24)
        self.voices = UnsafeMutableBufferPointer(start: voiceMemory, count: 24)
    }
    
    deinit {
        voices.baseAddress!.deinitialize(count: voices.count)
        voices.baseAddress!.deallocate()
    }

    public func allNotesOff() {
        for i in 0..<voices.count { voices[i].choke() }
    }

    public func setSampleRate(_ rate: Double) {
        self.sampleRate = rate
    }
    
    /// Zero-allocation, audio-thread-safe trigger from pattern and step
    public func triggerFixedPatternStep(pattern: UnsafePointer<RTPattern>, step: Int) {
        let hasAccent = (rt_hit(pattern, UInt32(0), UInt32(step)) > 0)
        let accentMultiplier: Float = hasAccent ? (1.0 + accentLevel * 0.80) : 1.0
        
        let ch = (rt_hit(pattern, UInt32(11), UInt32(step)) > 0)
        let oh = (rt_hit(pattern, UInt32(10), UInt32(step)) > 0)
        
        if (rt_hit(pattern, UInt32(1), UInt32(step)) > 0) { triggerBD(accentMultiplier: accentMultiplier) }
        if (rt_hit(pattern, UInt32(2), UInt32(step)) > 0) { triggerSD(accentMultiplier: accentMultiplier) }
        if (rt_hit(pattern, UInt32(3), UInt32(step)) > 0) { triggerLowTom(accentMultiplier: accentMultiplier) }
        if (rt_hit(pattern, UInt32(4), UInt32(step)) > 0) { triggerMidTom(accentMultiplier: accentMultiplier) }
        if (rt_hit(pattern, UInt32(5), UInt32(step)) > 0) { triggerHiTom(accentMultiplier: accentMultiplier) }
        if (rt_hit(pattern, UInt32(6), UInt32(step)) > 0) { triggerRimShot(accentMultiplier: accentMultiplier) }
        if (rt_hit(pattern, UInt32(7), UInt32(step)) > 0) { triggerClap(accentMultiplier: accentMultiplier) }
        if (rt_hit(pattern, UInt32(8), UInt32(step)) > 0) { triggerCowbell(accentMultiplier: accentMultiplier) }
        if (rt_hit(pattern, UInt32(9), UInt32(step)) > 0) { triggerCymbal(accentMultiplier: accentMultiplier) }
        
        // Redbird Manual p. 35, 148:
        // "on the 808, if you program open and closed hi-hat on the same step,
        // you will get a very short open hi-hat sound, that sounds very much like a closed hi-hat."
        if ch && oh {
            chokeHiHats()
            triggerOpenHiHat(accentMultiplier: accentMultiplier, shortDecay: true)
        } else {
            if ch {
                chokeHiHats()
                triggerClosedHiHat(accentMultiplier: accentMultiplier)
            }
            if oh {
                triggerOpenHiHat(accentMultiplier: accentMultiplier, shortDecay: false)
            }
        }
    }
    
    public func triggerPatternStep(pattern: TR808Pattern, step: Int) {
        let hasAccent = pattern.isStepTriggered(instrument: 0, step: step)
        let accentMultiplier: Float = hasAccent ? (1.0 + accentLevel * 0.80) : 1.0
        
        let ch = pattern.isStepTriggered(instrument: 11, step: step)
        let oh = pattern.isStepTriggered(instrument: 10, step: step)
        
        if pattern.isStepTriggered(instrument: 1, step: step) { triggerBD(accentMultiplier: accentMultiplier) }
        if pattern.isStepTriggered(instrument: 2, step: step) { triggerSD(accentMultiplier: accentMultiplier) }
        if pattern.isStepTriggered(instrument: 3, step: step) { triggerLowTom(accentMultiplier: accentMultiplier) }
        if pattern.isStepTriggered(instrument: 4, step: step) { triggerMidTom(accentMultiplier: accentMultiplier) }
        if pattern.isStepTriggered(instrument: 5, step: step) { triggerHiTom(accentMultiplier: accentMultiplier) }
        if pattern.isStepTriggered(instrument: 6, step: step) { triggerRimShot(accentMultiplier: accentMultiplier) }
        if pattern.isStepTriggered(instrument: 7, step: step) { triggerClap(accentMultiplier: accentMultiplier) }
        if pattern.isStepTriggered(instrument: 8, step: step) { triggerCowbell(accentMultiplier: accentMultiplier) }
        if pattern.isStepTriggered(instrument: 9, step: step) { triggerCymbal(accentMultiplier: accentMultiplier) }
        
        // Redbird Manual p. 35, 148:
        // "on the 808, if you program open and closed hi-hat on the same step,
        // you will get a very short open hi-hat sound, that sounds very much like a closed hi-hat."
        if ch && oh {
            chokeHiHats()
            triggerOpenHiHat(accentMultiplier: accentMultiplier, shortDecay: true)
        } else {
            if ch {
                chokeHiHats()
                triggerClosedHiHat(accentMultiplier: accentMultiplier)
            }
            if oh {
                triggerOpenHiHat(accentMultiplier: accentMultiplier, shortDecay: false)
            }
        }
    }
    
    /// Trigger step instruments from sequencer pattern
    public func triggerStep(steps: [Bool], totalAccent: Bool) {
        guard steps.count >= 12 else { return }
        
        let hasAccent = totalAccent || steps[0]
        let accentMultiplier: Float = hasAccent ? (1.0 + accentLevel * 0.80) : 1.0
        
        let ch = steps[11]
        let oh = steps[10]
        
        // 1: BD
        if steps[1] {
            triggerBD(accentMultiplier: accentMultiplier)
        }
        // 2: SD
        if steps[2] {
            triggerSD(accentMultiplier: accentMultiplier)
        }
        // 3: LT / LC
        if steps[3] {
            triggerLowTom(accentMultiplier: accentMultiplier)
        }
        // 4: MT / MC
        if steps[4] {
            triggerMidTom(accentMultiplier: accentMultiplier)
        }
        // 5: HT / HC
        if steps[5] {
            triggerHiTom(accentMultiplier: accentMultiplier)
        }
        // 6: RS / CL
        if steps[6] {
            triggerRimShot(accentMultiplier: accentMultiplier)
        }
        // 7: CP / MA
        if steps[7] {
            triggerClap(accentMultiplier: accentMultiplier)
        }
        // 8: CB
        if steps[8] {
            triggerCowbell(accentMultiplier: accentMultiplier)
        }
        // 9: CY
        if steps[9] {
            triggerCymbal(accentMultiplier: accentMultiplier)
        }
        // 10 & 11: OH / CH (Simultaneous rule)
        if ch && oh {
            chokeHiHats()
            triggerOpenHiHat(accentMultiplier: accentMultiplier, shortDecay: true)
        } else {
            if ch {
                chokeHiHats()
                triggerClosedHiHat(accentMultiplier: accentMultiplier)
            }
            if oh {
                triggerOpenHiHat(accentMultiplier: accentMultiplier, shortDecay: false)
            }
        }
    }
    
    private func chokeHiHats() {
        // Choke voice indices reserved for Open Hi-Hat (voices 20, 21)
        voices[20].choke()
        voices[21].choke()
    }
    
    private func triggerBD(accentMultiplier: Float) {
        guard let s = sample(id: 1000) else { return }
        let decayCoeff = Float(exp(-1.0 / (sampleRate * (0.18 + Double(bdDecay) * 1.8))))
        let toneCoeff = 0.18 + bdTone * 0.80
        let vel = bdLevel * accentMultiplier * 0.75
        voices[1].trigger(ptr: s.ptr, count: s.count, rate: 1.0, velocity: vel, decay: decayCoeff, tone: toneCoeff)
    }
    
    private func triggerSD(accentMultiplier: Float) {
        // Authentically select 1 of 5 tuned body samples (1001..1005) + pitch fine-tune
        let tuneIdx = min(4, max(0, Int(sdTune * 4.99)))
        let bodySampleId = 1001 + tuneIdx
        let fineRate = pow(2.0, Double(sdTune.truncatingRemainder(dividingBy: 0.25) - 0.125) * 0.4)
        
        // Authentically select 1 of 4 snappy noise samples (1006..1009)
        let snapIdx = min(3, max(0, Int(sdSnappy * 3.99)))
        let snapSampleId = 1006 + snapIdx
        
        let bodyGain = sdLevel * (0.38 * (1.1 - sdSnappy * 0.50)) * accentMultiplier
        let snapGain = sdLevel * (0.32 * (0.25 + sdSnappy * 1.10)) * accentMultiplier
        
        if let body = sample(id: bodySampleId) {
            voices[2].trigger(ptr: body.ptr, count: body.count, rate: fineRate, velocity: bodyGain, decay: 0.9992, tone: 0.95)
        }
        if let noise = sample(id: snapSampleId) {
            voices[3].trigger(ptr: noise.ptr, count: noise.count, rate: 1.0, velocity: snapGain, decay: 0.9985, tone: 0.90)
        }
    }
    
    private func triggerLowTom(accentMultiplier: Float) {
        // Sample 1020 (Low Conga LC) or 1016 (Low Tom LT)
        let sampleId = ltIsConga ? 1020 : 1016
        guard let s = sample(id: sampleId) else { return }
        let rate = pow(2.0, Double(ltTune - 0.5) * 0.6)
        let vel = ltLevel * accentMultiplier * 0.46
        voices[4].trigger(ptr: s.ptr, count: s.count, rate: rate, velocity: vel, decay: 0.9995)
    }
    
    private func triggerMidTom(accentMultiplier: Float) {
        // Sample 1015 (Mid Conga MC) or 1017 (Mid Tom MT)
        let sampleId = mtIsConga ? 1015 : 1017
        guard let s = sample(id: sampleId) else { return }
        let rate = pow(2.0, Double(mtTune - 0.5) * 0.6) * (mtIsConga ? 0.92 : 1.15)
        let vel = mtLevel * accentMultiplier * 0.46
        voices[6].trigger(ptr: s.ptr, count: s.count, rate: rate, velocity: vel, decay: 0.9995)
    }
    
    private func triggerHiTom(accentMultiplier: Float) {
        // Sample 1015 (High Conga HC with pitch up) or 1018 (Hi Tom HT)
        let sampleId = htIsConga ? 1015 : 1018
        guard let s = sample(id: sampleId) else { return }
        let rate = pow(2.0, Double(htTune - 0.5) * 0.6) * (htIsConga ? 1.25 : 1.45)
        let vel = htLevel * accentMultiplier * 0.46
        voices[8].trigger(ptr: s.ptr, count: s.count, rate: rate, velocity: vel, decay: 0.9995)
    }
    
    private func triggerRimShot(accentMultiplier: Float) {
        // Sample 1012 (Claves CL) or 1023 (Rim Shot RS)
        let sampleId = rsIsClaves ? 1012 : 1023
        guard let s = sample(id: sampleId) else { return }
        let vel = rsLevel * accentMultiplier * (rsIsClaves ? 0.36 : 0.42)
        voices[10].trigger(ptr: s.ptr, count: s.count, rate: 1.0, velocity: vel, decay: 0.999)
    }
    
    private func triggerClap(accentMultiplier: Float) {
        // Sample 1019 (Maracas MA) or 1021 (Hand Clap CP)
        let sampleId = cpIsMaracas ? 1019 : 1021
        guard let s = sample(id: sampleId) else { return }
        let vel = cpLevel * accentMultiplier * (cpIsMaracas ? 0.35 : 0.44)
        voices[12].trigger(ptr: s.ptr, count: s.count, rate: 1.0, velocity: vel, decay: 0.9992)
    }
    
    private func triggerCowbell(accentMultiplier: Float) {
        guard let s = sample(id: 1010) else { return }
        let vel = cbLevel * accentMultiplier * 0.34
        voices[14].trigger(ptr: s.ptr, count: s.count, rate: 1.0, velocity: vel, decay: 0.9993)
    }
    
    private func triggerCymbal(accentMultiplier: Float) {
        guard let s = sample(id: 1013) else { return }
        let decayCoeff = Float(exp(-1.0 / (sampleRate * (0.25 + Double(cyDecay) * 2.2))))
        let toneCoeff = 0.20 + cyTone * 0.75
        let vel = cyLevel * accentMultiplier * 0.38
        voices[16].trigger(ptr: s.ptr, count: s.count, rate: 1.0, velocity: vel, decay: decayCoeff, tone: toneCoeff)
    }
    
    private func triggerOpenHiHat(accentMultiplier: Float, shortDecay: Bool = false) {
        // Sample 1014 (Authentic 808 Open Hi-Hat)
        guard let s = sample(id: 1014) else { return }
        let decayTime = shortDecay ? 0.040 : (0.12 + Double(ohDecay) * 1.10)
        let decayCoeff = Float(exp(-1.0 / (sampleRate * decayTime)))
        let vel = (shortDecay ? chLevel : ohLevel) * accentMultiplier * 0.40
        voices[20].trigger(ptr: s.ptr, count: s.count, rate: 1.0, velocity: vel, decay: decayCoeff)
    }
    
    private func triggerClosedHiHat(accentMultiplier: Float) {
        // Sample 1011 (Authentic 808 Closed Hi-Hat)
        guard let s = sample(id: 1011) else { return }
        let vel = chLevel * accentMultiplier * 0.38
        voices[22].trigger(ptr: s.ptr, count: s.count, rate: 1.0, velocity: vel, decay: 0.998)
    }
    
    /// Hard real-time audio frame render (Stereo output)
    public func processSample() -> (left: Float, right: Float) {
        if isMuted { return (0.0, 0.0) }
        
        var sum: Float = 0.0
        for i in 0..<voices.count {
            if voices[i].isActive {
                sum += voices[i].renderSample()
            }
        }
        
        // Master drum bus headroom scaling
        sum *= (volume * 0.50)
        
        // Analog soft-clipping protection
        if sum > 0.85 {
            sum = 0.85 + tanhf((sum - 0.85) * 0.8) * 0.15
        } else if sum < -0.85 {
            sum = -0.85 + tanhf((sum + 0.85) * 0.8) * 0.15
        }
        
        let panL = cos(Float.pi * 0.25 * (pan + 1.0))
        let panR = sin(Float.pi * 0.25 * (pan + 1.0))
        
        var outL = sum * panL
        var outR = sum * panR
        if outL.isNaN || outL.isInfinite { outL = 0.0 }
        if outR.isNaN || outR.isInfinite { outR = 0.0 }
        return (outL, outR)
    }
}
