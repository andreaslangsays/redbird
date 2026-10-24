import RedbirdCore
// Test script to verify parsing and audio engine
import Foundation

@MainActor func testParserAndAudio() {
    setbuf(stdout, nil)
    let testPath = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources/RedbirdCore/Resources/FactorySongs/Redbird 1.0 Default Song.rbs").path
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: testPath)) else {
        print("Could not open required RBS fixture")
        exit(1)
    }
    
    guard let song = RBSParser.parse(data: data, filename: "DEMO.RBS") else {
        print("Failed to parse required RBS fixture")
        exit(1)
    }
    
    print("✓ Successfully parsed song: \(song.title)")
    print("  BPM: \(song.bpm)")
    print("  Mod: \(song.modName)")
    print("  Synth 1 Waveform: \(song.synth1Waveform), Selected Pattern: \(song.synth1SelectedPattern)")
    print("  TR-808 Selected Pattern: \(song.tr808SelectedPattern), Patterns count: \(song.tr808Patterns.count)")
    print("  TR-808 BD Tone: \(song.tr808BdTone), Decay: \(song.tr808BdDecay), Level: \(song.tr808BdLevel)")
    print("  TR-909 Selected Pattern: \(song.tr909SelectedPattern), Patterns count: \(song.tr909Patterns.count)")
    print("  TR-909 Flam Time: \(song.tr909FlamTime), Accent: \(song.tr909Accent)")
    print("  Master Vol: \(song.masterVolume), Delay: \(song.delaySteps) steps (Triplet: \(song.delayIsTriplet)), PCF Pat: \(song.pcfPattern), Dist: \(song.distAmount), Comp: \(song.compRatio)")
    
    let samples: PreparedSampleLibrary
    do { samples = try prepareSamples(urls: DrumSampleManager.bundledURLs()) }
    catch { print("Sample preparation failed: \(error)"); exit(1) }
    // Test TB-303
    let synth = TB303Synthesizer(sampleRate: 44100.0)
    synth.setWaveform(song.synth1Waveform)
    synth.cutoff = song.synth1Cutoff
    synth.resonance = song.synth1Reso
    // Test TB-303 Decay Variation
    let synthShort = TB303Synthesizer(sampleRate: 44100.0)
    synthShort.decay = 0.05
    synthShort.noteOn(midiNote: 36, accent: false, slide: false)
    for _ in 0..<3000 { _ = synthShort.processSample() }
    synthShort.noteOff()
    for _ in 0..<8000 { _ = synthShort.processSample() }
    let shortTail = synthShort.processSample().left
    
    let synthLong = TB303Synthesizer(sampleRate: 44100.0)
    synthLong.decay = 0.95
    synthLong.noteOn(midiNote: 36, accent: false, slide: false)
    for _ in 0..<3000 { _ = synthLong.processSample() }
    synthLong.noteOff()
    for _ in 0..<8000 { _ = synthLong.processSample() }
    let longTail = synthLong.processSample().left
    
    print("✓ TB-303 Decay Test: Short Tail = \(shortTail), Long Tail = \(longTail) (ratio: \(abs(longTail / max(1e-6, shortTail))))")
    assert(abs(longTail) > abs(shortTail) * 1.5, "Decay must produce longer tail when increased!")
    print("✓ DSP TB-303 Voice verified (Decay responds dynamically)")
    
    // Test TR-808
    let tr808 = TR808Synthesizer(sampleRate: 44100.0, samples: samples)
    let pat808 = song.tr808Patterns[song.tr808SelectedPattern]
    let step808 = (0..<12).map { pat808.isStepTriggered(instrument: $0, step: 0) }
    tr808.triggerStep(steps: step808, totalAccent: step808[0])
    var maxAmp808: Float = 0.0
    for _ in 0..<2000 {
        let (l, r) = tr808.processSample()
        maxAmp808 = max(maxAmp808, abs(l), abs(r))
        assert(!l.isNaN && !r.isNaN, "808 sample is NaN!")
    }
    print("✓ DSP TR-808 Voice verified (Peak: \(maxAmp808))")
    
    // Verify TR-808 synchronous pattern reactivity
    let state808 = TR808State()
    var callbackFired808 = false
    var reportedPattern808: TR808Pattern? = nil
    state808.onPatternChanged = { pat in
        callbackFired808 = true
        reportedPattern808 = pat
    }
    state808.toggleStepForSelectedInstrument(step: 5)
    assert(callbackFired808, "TR-808 onPatternChanged must fire synchronously on step toggle!")
    assert(reportedPattern808?.isStepTriggered(instrument: state808.selectedInstrument, step: 5) == true, "Pattern passed in callback must reflect the new step state!")
    print("✓ TR-808 Synchronous Pattern Reactivity verified (Zero Latency)")
    
    // All-instruments downbeat summing headroom test (808)
    let allInst808 = [Bool](repeating: true, count: 12)
    tr808.triggerStep(steps: allInst808, totalAccent: true)
    var allSum808: Float = 0.0
    for _ in 0..<2000 {
        let (l, r) = tr808.processSample()
        allSum808 = max(allSum808, abs(l), abs(r))
    }
    print("✓ TR-808 All-Voice Downbeat Sum Peak: \(allSum808)")
    assert(allSum808 > 0.1 && allSum808 <= 1.0, "TR-808 downbeat summing must maintain headroom!")
    
    // Test TR-909
    let tr909 = TR909Synthesizer(sampleRate: 44100.0, samples: samples)
    let pat909 = song.tr909Patterns[song.tr909SelectedPattern]
    let step909 = (0..<12).map { pat909.getStep(instrument: $0, step: 0) }
    tr909.triggerStep(steps: step909, totalAccent: step909[0] > 0)
    var maxAmp909: Float = 0.0
    for _ in 0..<2000 {
        let (l, r) = tr909.processSample()
        maxAmp909 = max(maxAmp909, abs(l), abs(r))
        assert(!l.isNaN && !r.isNaN, "909 sample is NaN!")
    }
    print("✓ DSP TR-909 Voice verified (Peak: \(maxAmp909))")
    
    // Verify TR-909 synchronous pattern reactivity
    let state909 = TR909State()
    var callbackFired909 = false
    var reportedPattern909: TR909Pattern? = nil
    state909.onPatternChanged = { pat in
        callbackFired909 = true
        reportedPattern909 = pat
    }
    state909.handleStepClick(step: 3)
    assert(callbackFired909, "TR-909 onPatternChanged must fire synchronously on step click!")
    assert(reportedPattern909?.getStep(instrument: state909.selectedInstrument, step: 3) == 1, "Pattern passed in callback must reflect the new step state!")
    print("✓ TR-909 Synchronous Pattern Reactivity verified (Zero Latency)")
    
    // All-instruments downbeat summing headroom test (909)
    let allInst909 = [UInt8](repeating: 2, count: 12) // all accented
    tr909.triggerStep(steps: allInst909, totalAccent: true)
    var allSum909: Float = 0.0
    for _ in 0..<2000 {
        let (l, r) = tr909.processSample()
        allSum909 = max(allSum909, abs(l), abs(r))
    }
    print("✓ TR-909 All-Voice Downbeat Sum Peak: \(allSum909)")
    assert(allSum909 > 0.1 && allSum909 <= 1.0, "TR-909 downbeat summing must maintain headroom!")
    
    // =========================================================================
    // Redbird v2.0.1 Official Manual Compliance Tests
    // =========================================================================
    
    // 1. TB-303 Dual Down + Up Octave Flags (Manual p. 44, 153)
    let stepDual = TB303Step(stepIndex: 0, note: 0, isDown: true, isUp: true)
    assert(stepDual.isDown && stepDual.isUp, "Both Down and Up must be allowed simultaneously!")
    assert(stepDual.octave == 0, "Activating both Down and Up must result in normal octave 0!")
    assert(stepDual.midiNoteNumber == 36, "C with both Down and Up must yield C2 (36)!")
    
    let tState = TB303State()
    tState.currentEditStep = TB303Step(stepIndex: 0, note: 0)
    tState.toggleDownForCurrentStep()
    assert(tState.currentEditStep.isDown && !tState.currentEditStep.isUp && tState.currentEditStep.octave == -1)
    tState.toggleUpForCurrentStep()
    assert(tState.currentEditStep.isDown && tState.currentEditStep.isUp && tState.currentEditStep.octave == 0, "Both LEDs lit, effective octave 0!")
    print("✓ TB-303 Dual Octave Up + Down verified (Manual p. 44, 153)")
    
    // 2. TB-303 Tune Knob Semitone Quantization (Manual p. 47, 154)
    let tuneSynth = TB303Synthesizer(sampleRate: 44100.0)
    tuneSynth.tune = 0.50
    assert(tuneSynth.oscillator.tuneSemitones == 0.0)
    tuneSynth.tune = 0.541 // slightly above center
    assert(tuneSynth.oscillator.tuneSemitones == 1.0, "Tune must be quantized to discrete semitones (expected 1, got \(tuneSynth.oscillator.tuneSemitones))")
    tuneSynth.tune = 1.0
    assert(tuneSynth.oscillator.tuneSemitones == 12.0)
    tuneSynth.tune = 0.0
    assert(tuneSynth.oscillator.tuneSemitones == -12.0)
    print("✓ TB-303 Tune Semitone Quantization verified (Manual p. 47, 154)")
    
    // 3. TB-303 Slide from a Pause (Manual p. 44)
    let slideSynth = TB303Synthesizer(sampleRate: 44100.0)
    // Step 0: Note C2
    slideSynth.noteOn(midiNote: 36, accent: false, slide: false)
    slideSynth.noteOff()
    // Step 1: Silent step with slide enabled at pitch E2 (40)
    slideSynth.pauseWithSlide(midiNote: 40)
    // Step 2: Next note arrives at pitch G2 (43), slide is OFF on this step
    slideSynth.noteOn(midiNote: 43, accent: false, slide: false)
    assert(slideSynth.oscillator.isSliding == true, "Next note must slide in from the silent step's pitch!")
    slideSynth.noteOff()
    print("✓ TB-303 Slide from a Pause verified (Manual p. 44)")
    
    // 4. TR-808 Simultaneous Open + Closed Hi-Hat (Manual p. 35, 148)
    // "on the 808, if you program open and closed hi-hat on the same step, you will get a very short open hi-hat sound, that sounds very much like a closed hi-hat."
    let test808 = TR808Synthesizer(sampleRate: 44100.0, samples: samples)
    var stepPat808 = TR808Pattern()
    stepPat808.setStep(instrument: 10, step: 0, on: true) // OH
    stepPat808.setStep(instrument: 11, step: 0, on: true) // CH
    test808.triggerPatternStep(pattern: stepPat808, step: 0)
    // Render and check that sound is produced
    var max808Hat: Float = 0.0
    for _ in 0..<1000 {
        let (l, r) = test808.processSample()
        max808Hat = max(max808Hat, abs(l), abs(r))
    }
    assert(max808Hat > 0.05, "Short Open Hi-Hat must sound when OH+CH are triggered simultaneously!")
    print("✓ TR-808 Simultaneous OH + CH verified (Manual p. 35, 148)")
    
    // 5. TR-909 Simultaneous Open + Closed Hi-Hat (Manual p. 35, 148)
    // "on the 909, if you program open and closed hi-hat on the same step, you will hear the open hi-hat sound."
    let test909 = TR909Synthesizer(sampleRate: 44100.0, samples: samples)
    var stepPat909 = TR909Pattern()
    stepPat909.setStep(instrument: 8, step: 0, value: 1) // CH soft
    stepPat909.setStep(instrument: 9, step: 0, value: 2) // OH loud
    test909.triggerPatternStep(pattern: stepPat909, step: 0)
    var max909Hat: Float = 0.0
    for _ in 0..<1000 {
        let (l, r) = test909.processSample()
        max909Hat = max(max909Hat, abs(l), abs(r))
    }
    assert(max909Hat > 0.05, "Open Hi-Hat must sound when OH+CH are triggered on 909!")
    print("✓ TR-909 Simultaneous OH + CH verified (Manual p. 35, 148)")
    
    // 6. TR-909 Quick Programming Modifier Shortcuts (Manual p. 30, 31)
    let s909 = TR909State()
    s909.clearCurrentPattern()
    s909.handleStepClick(step: 0, commandKey: false, optionKey: true) // Option-click = High (2)
    assert(s909.currentPattern.getStep(instrument: s909.selectedInstrument, step: 0) == 2)
    s909.handleStepClick(step: 0, commandKey: false, optionKey: true) // Option-click again = Off (0)
    assert(s909.currentPattern.getStep(instrument: s909.selectedInstrument, step: 0) == 0)
    
    s909.handleStepClick(step: 1, commandKey: true, optionKey: false) // Command-click = Low (1)
    assert(s909.currentPattern.getStep(instrument: s909.selectedInstrument, step: 1) == 1)
    s909.handleStepClick(step: 1, commandKey: true, optionKey: false) // Command-click again = Off (0)
    assert(s909.currentPattern.getStep(instrument: s909.selectedInstrument, step: 1) == 0)
    
    s909.handleStepClick(step: 2, commandKey: true, optionKey: true) // Command-Option-click = Flam (3)
    assert(s909.currentPattern.getStep(instrument: s909.selectedInstrument, step: 2) == 3)
    s909.handleStepClick(step: 2, commandKey: true, optionKey: true) // Command-Option-click again = Off (0)
    assert(s909.currentPattern.getStep(instrument: s909.selectedInstrument, step: 2) == 0)
    print("✓ TR-909 Quick Programming via Modifier Keys verified (Manual p. 30, 31)")
    
    // 7. Independent PCF routes and exclusive compressor routing.
    let engine = AudioEngine(startDevice: false, startPolling: false)
    engine.synth1State.pcfOn = true
    assert(engine.synth1State.pcfOn && !engine.synth2State.pcfOn && !engine.tr808State.pcfOn && !engine.tr909State.pcfOn)
    engine.tr808State.pcfOn = true
    assert(engine.synth1State.pcfOn && !engine.synth2State.pcfOn && engine.tr808State.pcfOn && !engine.tr909State.pcfOn, "PCF sources must stay independently enabled")
    
    engine.synth1State.compOn = true
    assert(engine.synth1State.compOn && !engine.synth2State.compOn && !engine.tr808State.compOn && !engine.tr909State.compOn && !engine.fxState.masterCompOn)
    engine.fxState.masterCompOn = true
    assert(!engine.synth1State.compOn && !engine.synth2State.compOn && !engine.tr808State.compOn && !engine.tr909State.compOn && engine.fxState.masterCompOn, "Compressor must be mutually exclusive across channels and master!")
    engine.tr909State.compOn = true
    assert(!engine.synth1State.compOn && !engine.synth2State.compOn && !engine.tr808State.compOn && engine.tr909State.compOn && !engine.fxState.masterCompOn)
    print("✓ Independent PCF sources and exclusive compressor routing verified")
    
    print("Testing playback...")
    engine.startPlayback()
    var left = [Float](repeating: 0, count: 512)
    var right = left
    engine.renderOffline(frameCount: 512, left: &left, right: &right)
    engine.stopPlayback()
    print("✓ Playback running safely without crash!")
    
    print("\n=======================================================")
    print("✓ ALL REDBIRD MANUAL RULES VERIFIED!")
    print("=======================================================\n")
}
