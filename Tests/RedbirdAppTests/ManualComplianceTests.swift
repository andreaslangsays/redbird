import RedbirdCore
import XCTest
@testable import Redbird

@MainActor final class ManualComplianceTests: XCTestCase {
    func testManualRule1() {
    // 1. TB-303 Dual Down + Up Octave Flags (Manual p. 44, 153)
    let stepDual = TB303Step(stepIndex: 0, note: 0, isDown: true, isUp: true)
    XCTAssert(stepDual.isDown && stepDual.isUp, "Both Down and Up must be allowed simultaneously!")
    XCTAssert(stepDual.octave == 0, "Activating both Down and Up must result in normal octave 0!")
    XCTAssert(stepDual.midiNoteNumber == 36, "C with both Down and Up must yield C2 (36)!")
    
    let tState = TB303State()
    tState.currentEditStep = TB303Step(stepIndex: 0, note: 0)
    tState.toggleDownForCurrentStep()
    XCTAssert(tState.currentEditStep.isDown && !tState.currentEditStep.isUp && tState.currentEditStep.octave == -1)
    tState.toggleUpForCurrentStep()
    XCTAssert(tState.currentEditStep.isDown && tState.currentEditStep.isUp && tState.currentEditStep.octave == 0, "Both LEDs lit, effective octave 0!")
    print("✓ TB-303 Dual Octave Up + Down verified (Manual p. 44, 153)")
    
    }
    func testManualRule2() {
    // 2. TB-303 Tune Knob Semitone Quantization (Manual p. 47, 154)
    let tuneSynth = TB303Synthesizer(sampleRate: 44100.0)
    tuneSynth.tune = 0.50
    XCTAssert(tuneSynth.oscillator.tuneSemitones == 0.0)
    tuneSynth.tune = 0.541 // slightly above center
    XCTAssert(tuneSynth.oscillator.tuneSemitones == 1.0, "Tune must be quantized to discrete semitones (expected 1, got \(tuneSynth.oscillator.tuneSemitones))")
    tuneSynth.tune = 1.0
    XCTAssert(tuneSynth.oscillator.tuneSemitones == 12.0)
    tuneSynth.tune = 0.0
    XCTAssert(tuneSynth.oscillator.tuneSemitones == -12.0)
    print("✓ TB-303 Tune Semitone Quantization verified (Manual p. 47, 154)")
    
    }
    func testManualRule3() {
    // 3. TB-303 Slide from a Pause (Manual p. 44)
    let slideSynth = TB303Synthesizer(sampleRate: 44100.0)
    // Step 0: Note C2
    slideSynth.noteOn(midiNote: 36, accent: false, slide: false)
    slideSynth.noteOff()
    // Step 1: Silent step with slide enabled at pitch E2 (40)
    slideSynth.pauseWithSlide(midiNote: 40)
    // Step 2: Next note arrives at pitch G2 (43), slide is OFF on this step
    slideSynth.noteOn(midiNote: 43, accent: false, slide: false)
    XCTAssert(slideSynth.oscillator.isSliding == true, "Next note must slide in from the silent step's pitch!")
    slideSynth.noteOff()
    print("✓ TB-303 Slide from a Pause verified (Manual p. 44)")
    
    }
    func testManualRule4() throws {
    // 4. TR-808 Simultaneous Open + Closed Hi-Hat (Manual p. 35, 148)
    // "on the 808, if you program open and closed hi-hat on the same step, you will get a very short open hi-hat sound, that sounds very much like a closed hi-hat."
    let test808 = TR808Synthesizer(sampleRate: 44100.0, samples: try prepareSamples(urls: DrumSampleManager.bundledURLs()))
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
    XCTAssert(max808Hat > 0.05, "Short Open Hi-Hat must sound when OH+CH are triggered simultaneously!")
    print("✓ TR-808 Simultaneous OH + CH verified (Manual p. 35, 148)")
    
    }
    func testManualRule5() throws {
    // 5. TR-909 Simultaneous Open + Closed Hi-Hat (Manual p. 35, 148)
    // "on the 909, if you program open and closed hi-hat on the same step, you will hear the open hi-hat sound."
    let test909 = TR909Synthesizer(sampleRate: 44100.0, samples: try prepareSamples(urls: DrumSampleManager.bundledURLs()))
    var stepPat909 = TR909Pattern()
    stepPat909.setStep(instrument: 8, step: 0, value: 1) // CH soft
    stepPat909.setStep(instrument: 9, step: 0, value: 2) // OH loud
    test909.triggerPatternStep(pattern: stepPat909, step: 0)
    var max909Hat: Float = 0.0
    for _ in 0..<1000 {
        let (l, r) = test909.processSample()
        max909Hat = max(max909Hat, abs(l), abs(r))
    }
    XCTAssert(max909Hat > 0.05, "Open Hi-Hat must sound when OH+CH are triggered on 909!")
    print("✓ TR-909 Simultaneous OH + CH verified (Manual p. 35, 148)")
    
    }
    func testManualRule6() {
    // 6. TR-909 Quick Programming Modifier Shortcuts (Manual p. 30, 31)
    let s909 = TR909State()
    s909.clearCurrentPattern()
    s909.handleStepClick(step: 0, commandKey: false, optionKey: true) // Option-click = High (2)
    XCTAssert(s909.currentPattern.getStep(instrument: s909.selectedInstrument, step: 0) == 2)
    s909.handleStepClick(step: 0, commandKey: false, optionKey: true) // Option-click again = Off (0)
    XCTAssert(s909.currentPattern.getStep(instrument: s909.selectedInstrument, step: 0) == 0)
    
    s909.handleStepClick(step: 1, commandKey: true, optionKey: false) // Command-click = Low (1)
    XCTAssert(s909.currentPattern.getStep(instrument: s909.selectedInstrument, step: 1) == 1)
    s909.handleStepClick(step: 1, commandKey: true, optionKey: false) // Command-click again = Off (0)
    XCTAssert(s909.currentPattern.getStep(instrument: s909.selectedInstrument, step: 1) == 0)
    
    s909.handleStepClick(step: 2, commandKey: true, optionKey: true) // Command-Option-click = Flam (3)
    XCTAssert(s909.currentPattern.getStep(instrument: s909.selectedInstrument, step: 2) == 3)
    s909.handleStepClick(step: 2, commandKey: true, optionKey: true) // Command-Option-click again = Off (0)
    XCTAssert(s909.currentPattern.getStep(instrument: s909.selectedInstrument, step: 2) == 0)
    print("✓ TR-909 Quick Programming via Modifier Keys verified (Manual p. 30, 31)")
    
    }
    func testManualRule7() {
    // 7. Legacy songs keep multiple PCF sources and exclusive compressor routing.
    let engine = AudioEngine(startDevice: false, startPolling: false)
    engine.restoreMixer(nil)
    defer { engine.shutdown() }
    engine.synth1State.pcfOn = true
    XCTAssert(engine.synth1State.pcfOn && !engine.synth2State.pcfOn && !engine.tr808State.pcfOn && !engine.tr909State.pcfOn)
    engine.tr808State.pcfOn = true
    XCTAssert(engine.synth1State.pcfOn && !engine.synth2State.pcfOn && engine.tr808State.pcfOn && !engine.tr909State.pcfOn, "PCF sources are independently selectable")
    
    engine.synth1State.compOn = true
    XCTAssert(engine.synth1State.compOn && !engine.synth2State.compOn && !engine.tr808State.compOn && !engine.tr909State.compOn && !engine.fxState.masterCompOn)
    engine.fxState.masterCompOn = true
    XCTAssert(!engine.synth1State.compOn && !engine.synth2State.compOn && !engine.tr808State.compOn && !engine.tr909State.compOn && engine.fxState.masterCompOn, "Compressor must be mutually exclusive across channels and master!")
    engine.tr909State.compOn = true
    XCTAssert(!engine.synth1State.compOn && !engine.synth2State.compOn && !engine.tr808State.compOn && engine.tr909State.compOn && !engine.fxState.masterCompOn)
    print("✓ Independent PCF sources and exclusive compressor routing verified")
    
    }
    func testVersionedRBSFixture() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let url = root.appendingPathComponent("Sources/RedbirdCore/Resources/FactorySongs/Redbird 1.0 Default Song.rbs")
        let song = try XCTUnwrap(RBSParser.parse(data: try Data(contentsOf: url), filename: url.lastPathComponent))
        XCTAssertEqual(song.tr808Patterns.count, 32)
    }
}
