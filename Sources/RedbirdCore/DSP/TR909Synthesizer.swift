import Foundation
import RealtimeSupport

/// Scheduled secondary hit for 909 flam hits
public struct FlamQueueItem {
    public var isActive: Bool = false
    public var countdownSamples: Int = 0
    public var instrumentIndex: Int = 0
    public var velocity: Float = 0.0
    
    public init() {}
}

/// Prepared sample-based TR-909 Drum Synthesizer
public final class TR909Synthesizer {
    private var sampleRate: Double = 44100.0
    
    // Fixed Voice Pool (Real-time thread safety, no allocations)
    private let sampleLibrary: PreparedSampleLibrary
    private let sampleTable: UnsafePointer<PreparedSample>
    @inline(__always) private func sample(id: Int) -> PreparedSample? {
        guard id >= 1000 && id <= 1045 else { return nil }
        return sampleTable[id - 1000]
    }
    private let voices: UnsafeMutableBufferPointer<DrumVoice>
    private let maxVoices = 28
    
    // Flam Queue (Up to 12 simultaneous delayed hits)
    private let flamQueue: UnsafeMutableBufferPointer<FlamQueueItem>
    
    // Knobs
    public var accentLevel: Float = 0.58
    public var flamTime: Float = 0.40 // 10ms..60ms
    
    public var bdTune: Float = 0.50
    public var bdAttack: Float = 0.65
    public var bdDecay: Float = 0.55
    public var bdLevel: Float = 0.85
    
    public var sdTune: Float = 0.50
    public var sdTone: Float = 0.55
    public var sdSnappy: Float = 0.65
    public var sdLevel: Float = 0.80
    
    public var ltTune: Float = 0.50
    public var ltDecay: Float = 0.50
    public var ltLevel: Float = 0.70
    
    public var mtTune: Float = 0.50
    public var mtDecay: Float = 0.50
    public var mtLevel: Float = 0.70
    
    public var htTune: Float = 0.50
    public var htDecay: Float = 0.50
    public var htLevel: Float = 0.70
    
    public var rsLevel: Float = 0.75
    public var cpLevel: Float = 0.75
    
    public var chDecay: Float = 0.50
    public var ohDecay: Float = 0.65
    public var hhLevel: Float = 0.75 // Shared CH & OH level
    
    public var ccTune: Float = 0.50
    public var ccLevel: Float = 0.75
    
    public var rcTune: Float = 0.50
    public var rcLevel: Float = 0.75
    
    // Mixer Strip
    public var volume: Float = 0.80
    public var pan: Float = 0.0 // -1.0 .. +1.0
    public var delaySend: Float = 0.0
    public var isMuted: Bool = false
    
    public init(sampleRate: Double = 44100.0, samples: PreparedSampleLibrary) {
        self.sampleLibrary = samples
        self.sampleTable = samples.entries
        self.sampleRate = sampleRate
        let voiceMemory = UnsafeMutablePointer<DrumVoice>.allocate(capacity: 28)
        voiceMemory.initialize(repeating: DrumVoice(), count: 28)
        self.voices = UnsafeMutableBufferPointer(start: voiceMemory, count: 28)
        let flamMemory = UnsafeMutablePointer<FlamQueueItem>.allocate(capacity: 12)
        flamMemory.initialize(repeating: FlamQueueItem(), count: 12)
        self.flamQueue = UnsafeMutableBufferPointer(start: flamMemory, count: 12)
    }
    
    deinit {
        voices.baseAddress!.deinitialize(count: voices.count)
        voices.baseAddress!.deallocate()
        flamQueue.baseAddress!.deinitialize(count: flamQueue.count)
        flamQueue.baseAddress!.deallocate()
    }

    public func allNotesOff() {
        for i in 0..<voices.count { voices[i].choke() }
        for i in 0..<flamQueue.count { flamQueue[i].isActive = false }
    }

    public func setSampleRate(_ rate: Double) {
        self.sampleRate = rate
    }
    
    /// Trigger step instruments from sequencer pattern
    /// Zero-allocation, audio-thread-safe trigger from pattern and step
    public func triggerFixedPatternStep(pattern: UnsafePointer<RTPattern>, step: Int) {
        let hasTotalAccent = (rt_hit(pattern, UInt32(0), UInt32(step)) > 0)
        let totalAccentMul: Float = hasTotalAccent ? (1.0 + accentLevel * 0.80) : 1.0
        let flamDelay = Int(sampleRate * (0.010 + Double(flamTime) * 0.050))
        
        let chHit = rt_hit(pattern, UInt32(8), UInt32(step))
        let ohHit = rt_hit(pattern, UInt32(9), UInt32(step))
        
        // Redbird Manual p. 35, 148:
        // "on the 909, if you program open and closed hi-hat on the same step, you will hear the open hi-hat sound."
        if ohHit == 0 && chHit > 0 {
            chokeHiHats()
        }
        
        for inst in 1..<12 {
            let hitType = rt_hit(pattern, UInt32(inst), UInt32(step))
            if hitType == 0 { continue }
            if inst == 8 && ohHit > 0 { continue } // Open Hi-Hat overrides Closed Hi-Hat
            
            var baseVel: Float = (hitType == 2) ? 1.0 : 0.65
            if hitType == 3 {
                baseVel = 0.70
                scheduleFlam(inst: inst, delay: flamDelay, vel: 1.0 * totalAccentMul)
            }
            let finalVel = baseVel * totalAccentMul
            fireInstrument(inst: inst, velocity: finalVel)
        }
    }
    
    public func triggerPatternStep(pattern: TR909Pattern, step: Int) {
        let hasTotalAccent = (pattern.getStep(instrument: 0, step: step) > 0)
        let totalAccentMul: Float = hasTotalAccent ? (1.0 + accentLevel * 0.80) : 1.0
        let flamDelay = Int(sampleRate * (0.010 + Double(flamTime) * 0.050))
        
        let chHit = pattern.getStep(instrument: 8, step: step)
        let ohHit = pattern.getStep(instrument: 9, step: step)
        
        // Redbird Manual p. 35, 148:
        // "on the 909, if you program open and closed hi-hat on the same step, you will hear the open hi-hat sound."
        if ohHit == 0 && chHit > 0 {
            chokeHiHats()
        }
        
        for inst in 1..<12 {
            let hitType = pattern.getStep(instrument: inst, step: step)
            if hitType == 0 { continue }
            if inst == 8 && ohHit > 0 { continue } // Open Hi-Hat overrides Closed Hi-Hat
            
            var baseVel: Float = (hitType == 2) ? 1.0 : 0.65
            if hitType == 3 {
                baseVel = 0.70
                scheduleFlam(inst: inst, delay: flamDelay, vel: 1.0 * totalAccentMul)
            }
            let finalVel = baseVel * totalAccentMul
            fireInstrument(inst: inst, velocity: finalVel)
        }
    }
    
    /// Trigger step from array of hit types
    public func triggerStep(steps: [UInt8], totalAccent: Bool) {
        guard steps.count >= 12 else { return }
        
        let hasTotalAccent = totalAccent || (steps[0] > 0)
        let totalAccentMul: Float = hasTotalAccent ? (1.0 + accentLevel * 0.80) : 1.0
        
        // Flam delay in audio samples (10ms to 60ms)
        let flamDelay = Int(sampleRate * (0.010 + Double(flamTime) * 0.050))
        
        let chHit = steps[8]
        let ohHit = steps[9]
        if ohHit == 0 && chHit > 0 {
            chokeHiHats()
        }
        
        for inst in 1..<12 {
            let hitType = steps[inst]
            if hitType == 0 { continue }
            if inst == 8 && ohHit > 0 { continue } // Open Hi-Hat overrides Closed Hi-Hat
            
            var baseVel: Float = (hitType == 2) ? 1.0 : 0.65
            if hitType == 3 {
                // Flam hit: primary hit now, secondary hit scheduled
                baseVel = 0.70
                scheduleFlam(inst: inst, delay: flamDelay, vel: 1.0 * totalAccentMul)
            }
            
            let finalVel = baseVel * totalAccentMul
            fireInstrument(inst: inst, velocity: finalVel)
        }
    }
    
    private func chokeHiHats() {
        // Voices 20, 21 reserved for Open Hi-Hat
        voices[20].choke()
        voices[21].choke()
    }
    
    private func scheduleFlam(inst: Int, delay: Int, vel: Float) {
        for i in 0..<flamQueue.count {
            if !flamQueue[i].isActive {
                flamQueue[i].isActive = true
                flamQueue[i].countdownSamples = delay
                flamQueue[i].instrumentIndex = inst
                flamQueue[i].velocity = vel
                break
            }
        }
    }
    
    private func fireInstrument(inst: Int, velocity: Float) {
        switch inst {
        case 1: triggerBD(velocity: velocity)
        case 2: triggerSD(velocity: velocity)
        case 3: triggerLowTom(velocity: velocity)
        case 4: triggerMidTom(velocity: velocity)
        case 5: triggerHiTom(velocity: velocity)
        case 6: triggerRimShot(velocity: velocity)
        case 7: triggerClap(velocity: velocity)
        case 8: triggerClosedHiHat(velocity: velocity)
        case 9: triggerOpenHiHat(velocity: velocity)
        case 10: triggerCrash(velocity: velocity)
        case 11: triggerRide(velocity: velocity)
        default: break
        }
    }
    
    private func triggerBD(velocity: Float) {
        // Authentically select 1 of 4 dedicated 909 BD samples (1025..1028)
        let bdIdx = min(3, max(0, Int(bdTune * 3.99)))
        let bodyId = 1025 + bdIdx
        let fineRate = pow(2.0, Double(bdTune.truncatingRemainder(dividingBy: 0.25) - 0.125) * 0.3)
        let decayCoeff = Float(exp(-1.0 / (sampleRate * (0.12 + Double(bdDecay) * 1.30))))
        let vel = bdLevel * velocity * 0.75
        
        if let body = sample(id: bodyId) {
            voices[1].trigger(ptr: body.ptr, count: body.count, rate: fineRate, velocity: vel, decay: decayCoeff)
        }
        if bdAttack > 0.05, let click = sample(id: 1040) {
            let clickVel = vel * bdAttack * 0.38
            voices[0].trigger(ptr: click.ptr, count: click.count, rate: 1.0, velocity: clickVel, decay: 0.995)
        }
    }
    
    private func triggerSD(velocity: Float) {
        // Authentically select 1 of 5 tuned body samples (1029..1033)
        let sdTuneIdx = min(4, max(0, Int(sdTune * 4.99)))
        let bodyId = 1029 + sdTuneIdx
        let fineRate = pow(2.0, Double(sdTune.truncatingRemainder(dividingBy: 0.20) - 0.10) * 0.3)
        
        // Authentically select 1 of 3 snappy noise samples (1034..1036)
        let snapIdx = min(2, max(0, Int(sdSnappy * 2.99)))
        let snapId = 1034 + snapIdx
        let toneDecay = Float(exp(-1.0 / (sampleRate * (0.04 + Double(sdTone) * 0.35))))
        
        let bodyVel = sdLevel * (0.38 * (1.1 - sdSnappy * 0.50)) * velocity
        let snapVel = sdLevel * (0.32 * (0.25 + sdSnappy * 1.10)) * velocity
        
        if let body = sample(id: bodyId) {
            voices[2].trigger(ptr: body.ptr, count: body.count, rate: fineRate, velocity: bodyVel, decay: 0.9992)
        }
        if let noise = sample(id: snapId) {
            voices[3].trigger(ptr: noise.ptr, count: noise.count, rate: 1.0, velocity: snapVel, decay: toneDecay)
        }
    }
    
    private func triggerLowTom(velocity: Float) {
        // Sample 1037 (Authentic 909 Low Tom)
        guard let s = sample(id: 1037) else { return }
        let rate = pow(2.0, Double(ltTune - 0.5) * 0.6)
        let decayCoeff = Float(exp(-1.0 / (sampleRate * (0.12 + Double(ltDecay) * 0.70))))
        let vel = ltLevel * velocity * 0.46
        voices[4].trigger(ptr: s.ptr, count: s.count, rate: rate, velocity: vel, decay: decayCoeff)
    }
    
    private func triggerMidTom(velocity: Float) {
        // Sample 1038 (Authentic 909 Mid Tom)
        guard let s = sample(id: 1038) else { return }
        let rate = pow(2.0, Double(mtTune - 0.5) * 0.6) * 1.15
        let decayCoeff = Float(exp(-1.0 / (sampleRate * (0.12 + Double(mtDecay) * 0.70))))
        let vel = mtLevel * velocity * 0.46
        voices[6].trigger(ptr: s.ptr, count: s.count, rate: rate, velocity: vel, decay: decayCoeff)
    }
    
    private func triggerHiTom(velocity: Float) {
        // Sample 1039 (Authentic 909 Hi Tom)
        guard let s = sample(id: 1039) else { return }
        let rate = pow(2.0, Double(htTune - 0.5) * 0.6) * 1.35
        let decayCoeff = Float(exp(-1.0 / (sampleRate * (0.12 + Double(htDecay) * 0.70))))
        let vel = htLevel * velocity * 0.46
        voices[8].trigger(ptr: s.ptr, count: s.count, rate: rate, velocity: vel, decay: decayCoeff)
    }
    
    private func triggerRimShot(velocity: Float) {
        // Sample 1040 (Authentic 909 Rim Shot)
        guard let s = sample(id: 1040) else { return }
        let vel = rsLevel * velocity * 0.40
        voices[10].trigger(ptr: s.ptr, count: s.count, rate: 1.0, velocity: vel, decay: 0.999)
    }
    
    private func triggerClap(velocity: Float) {
        // Sample 1041 (Authentic 909 Hand Clap)
        guard let s = sample(id: 1041) else { return }
        let vel = cpLevel * velocity * 0.44
        voices[12].trigger(ptr: s.ptr, count: s.count, rate: 1.0, velocity: vel, decay: 0.9992)
    }
    
    private func triggerClosedHiHat(velocity: Float) {
        // Sample 1042 (Authentic 909 Closed Hi-Hat)
        guard let s = sample(id: 1042) else { return }
        let decayCoeff = Float(exp(-1.0 / (sampleRate * (0.02 + Double(chDecay) * 0.15))))
        let vel = hhLevel * velocity * 0.38
        voices[18].trigger(ptr: s.ptr, count: s.count, rate: 1.0, velocity: vel, decay: decayCoeff)
    }
    
    private func triggerOpenHiHat(velocity: Float) {
        // Sample 1043 (Authentic 909 Open Hi-Hat)
        guard let s = sample(id: 1043) else { return }
        let decayCoeff = Float(exp(-1.0 / (sampleRate * (0.10 + Double(ohDecay) * 0.85))))
        let vel = hhLevel * velocity * 0.40
        voices[20].trigger(ptr: s.ptr, count: s.count, rate: 1.0, velocity: vel, decay: decayCoeff)
    }
    
    private func triggerCrash(velocity: Float) {
        // Sample 1044 (Authentic 909 Crash Cymbal)
        guard let s = sample(id: 1044) else { return }
        let rate = pow(2.0, Double(ccTune - 0.5) * 0.4)
        let vel = ccLevel * velocity * 0.38
        voices[22].trigger(ptr: s.ptr, count: s.count, rate: rate, velocity: vel, decay: 0.9997)
    }
    
    private func triggerRide(velocity: Float) {
        // Sample 1045 (Authentic 909 Ride Cymbal)
        guard let s = sample(id: 1045) else { return }
        let rate = pow(2.0, Double(rcTune - 0.5) * 0.4)
        let vel = rcLevel * velocity * 0.38
        voices[24].trigger(ptr: s.ptr, count: s.count, rate: rate, velocity: vel, decay: 0.9998)
    }
    
    /// Hard real-time audio frame render (Stereo output)
    public func processSample() -> (left: Float, right: Float) {
        if isMuted { return (0.0, 0.0) }
        
        // Service Flam queue countdowns
        for i in 0..<flamQueue.count {
            if flamQueue[i].isActive {
                flamQueue[i].countdownSamples -= 1
                if flamQueue[i].countdownSamples <= 0 {
                    flamQueue[i].isActive = false
                    fireInstrument(inst: flamQueue[i].instrumentIndex, velocity: flamQueue[i].velocity)
                }
            }
        }
        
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
