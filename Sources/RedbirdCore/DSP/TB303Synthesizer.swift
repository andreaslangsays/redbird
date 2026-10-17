import Foundation

public final class TB303Synthesizer {
    public let oscillator: TB303Oscillator
    public let filter: DiodeLadderFilter
    public let envelope: TB303Envelope
    
    private var sampleRate: Float = 44100.0
    
    // Front panel knob parameters (normalized 0.0 to 1.0)
    // Redbird Manual p. 47, 154: The range is +/- 1 octaves in steps of semitones
    public var tune: Float = 0.5 { // 0.5 is center (0 semitones)
        didSet {
            oscillator.tuneSemitones = round((tune - 0.5) * 24.0) // discrete +/- 12 semitones
            if isPlayingLegato {
                let freq = 440.0 * pow(2.0, Float(currentMidiNote - 69) / 12.0)
                oscillator.setTargetFrequency(freq, immediate: !oscillator.isSliding)
            }
        }
    }
    public var cutoff: Float = 0.4 // Cutoff knob 0..1
    public var resonance: Float = 0.6 // Resonance knob 0..1
    public var envMod: Float = 0.6 // Env Mod depth knob 0..1
    public var decay: Float = 0.5 { // Decay knob 0..1
        didSet {
            envelope.decayParam = decay
        }
    }
    public var accent: Float = 0.6 // Accent amount knob 0..1
    
    // Mixer Strip parameters
    public var volume: Float = 0.8
    public var pan: Float = 0.0 // -1.0 (left) to 1.0 (right)
    public var delaySend: Float = 0.0
    public var distEnabled: Bool = false
    public var pcfEnabled: Bool = false
    public var compEnabled: Bool = false
    
    // Internal note tracking
    private var currentMidiNote: Int = 36
    private var isPlayingLegato: Bool = false
    private var slideFromPausePending: Bool = false
    
    public init(sampleRate: Float = 44100.0) {
        self.sampleRate = sampleRate
        self.oscillator = TB303Oscillator(sampleRate: sampleRate)
        self.filter = DiodeLadderFilter(sampleRate: sampleRate)
        self.envelope = TB303Envelope(sampleRate: sampleRate)
        envelope.decayParam = decay
        oscillator.tuneSemitones = 0.0
    }
    
    public func setSampleRate(_ rate: Float) {
        self.sampleRate = rate
        oscillator.setSampleRate(rate)
        filter.setSampleRate(rate)
        envelope.setSampleRate(rate)
    }
    
    public func setWaveform(_ wave: TB303Waveform) {
        oscillator.waveform = wave
    }
    
    /// Redbird Manual p. 44: Sliding from a Pause
    /// If a step is set to pause it won't sound. However, if Slide is activated for that silent step,
    /// the next note will still slide in to the right pitch, starting from this silent step's pitch.
    public func pauseWithSlide(midiNote: Int) {
        let freq = 440.0 * pow(2.0, Float(midiNote - 69) / 12.0)
        oscillator.setTargetFrequency(freq, immediate: true)
        oscillator.isSliding = false
        envelope.gate = false
        isPlayingLegato = true
        slideFromPausePending = true
        currentMidiNote = midiNote
    }
    
    public func noteOn(midiNote: Int, accent: Bool, slide: Bool) {
        let freq = 440.0 * pow(2.0, Float(midiNote - 69) / 12.0)
        
        envelope.isAccentedNote = accent
        let shouldSlide = (slide || slideFromPausePending) && isPlayingLegato
        oscillator.isSliding = shouldSlide
        oscillator.setTargetFrequency(freq, immediate: !shouldSlide)
        
        if isPlayingLegato && slide && !slideFromPausePending {
            envelope.retriggerLegato(accented: accent)
        } else {
            envelope.gate = true
            envelope.trigger()
        }
        
        isPlayingLegato = true
        slideFromPausePending = false
        currentMidiNote = midiNote
    }
    
    public func noteOff() {
        envelope.gate = false
        isPlayingLegato = false
        oscillator.isSliding = false
        slideFromPausePending = false
    }
    
    @inline(__always)
    public func processSample() -> (left: Float, right: Float) {
        // Step 1: Oscillator
        let rawOsc = oscillator.processSample()
        
        // Step 2: Envelopes
        let (vcfEnv, vcaEnv) = envelope.process()
        
        // Step 3: Modulate Filter Cutoff
        // Base cutoff frequency: 200 Hz to 5000 Hz
        let baseCutoffHz = 180.0 * pow(2.0, cutoff * 5.2)
        
        // Env mod boost: up to +5 octaves
        let envModOctaves = envMod * 4.2 * vcfEnv
        
        // Accent boost on cutoff
        let accentCutoffBump = envelope.isAccentedNote ? (accent * 1.6 * vcfEnv) : 0.0
        
        let modulatedCutoff = baseCutoffHz * pow(2.0, envModOctaves + accentCutoffBump)
        filter.cutoff = modulatedCutoff
        
        // Resonance setting
        filter.resonance = resonance * 0.98
        
        // Step 4: Diode Ladder Filter
        let filtered = filter.processSample(rawOsc)
        
        // Step 5: VCA and Volume
        var output = filtered * vcaEnv * volume
        
        // Built-in subtle saturation if overdrive/accent hits hard
        if envelope.isAccentedNote {
            output *= (1.0 + accent * 0.4)
        }
        
        // Stereo panning
        let panAngle = (pan + 1.0) * 0.25 * Float.pi // 0 to pi/2
        var left = output * cos(panAngle)
        var right = output * sin(panAngle)
        if left.isNaN || left.isInfinite { left = 0.0 }
        if right.isNaN || right.isInfinite { right = 0.0 }
        
        return (left, right)
    }
}
