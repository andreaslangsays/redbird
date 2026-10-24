import Foundation

public enum RenderStatus { case ok, invalidBuffer, invalidEvents }
public struct RenderStats {
    public let status: RenderStatus
    public let peakLeft: Float, peakRight: Float, guardGain: Float
}
private struct UnitParameters {
    var distortion = WarmDistortion(sampleRate: 44100)
    let volume: DSPParameter, pan: DSPParameter, mix: DSPParameter, dist: DSPParameter, pcf: DSPParameter, comp: DSPParameter, send: DSPParameter
}

/// Single render owner. prepare/state/restore happen with rendering stopped. No device or UI dependency.
public final class ReferenceEngine {
    public let sampleRate: Double, maxFrames: Int
    public private(set) var sampleTime: UInt64 = 0
    private let parameters: UnsafeMutablePointer<SmoothedValue>
    private let rampIndices: UnsafeMutablePointer<Int>
    private var rampCount = 0
    private var bass1: BassVoice, bass2: BassVoice
    private let drums808: DrumMachine, drums909: DrumMachine
    private let distortion = OriginalDistortion()
    private var pcfL: PatternFilter, pcfR: PatternFilter, pcfEnvelope = PCFEnvelope()
    private var compressor: StereoCompressor, outputGuard: OutputGuard
    private let delay: TempoDelay
    private let units: UnsafeMutablePointer<UnitParameters>
    private var controlCounter=0, pcfCutoff: Float = 0.5
    public init(sampleRate: Double, maxFrames: Int, samples: SampleBank) throws {
        guard sampleRate.isFinite,(22050...192000).contains(sampleRate),(1...4096).contains(maxFrames) else { throw DSPError.invalidConfiguration }
        self.sampleRate=sampleRate;self.maxFrames=maxFrames
        parameters = .allocate(capacity: 384);parameters.initialize(repeating: SmoothedValue(),count: 384)
        rampIndices = .allocate(capacity: 384);rampIndices.initialize(repeating: 0,count: 384)
        units = .allocate(capacity: 4)
        units.advanced(by:0).initialize(to: UnitParameters(volume:.s1Volume,pan:.s1Pan,mix:.s1IsMixOn,dist:.s1DistOn,pcf:.s1PcfOn,comp:.s1CompOn,send:.s1DelaySend))
        units.advanced(by:1).initialize(to: UnitParameters(volume:.s2Volume,pan:.s2Pan,mix:.s2IsMixOn,dist:.s2DistOn,pcf:.s2PcfOn,comp:.s2CompOn,send:.s2DelaySend))
        units.advanced(by:2).initialize(to: UnitParameters(volume:.d8Volume,pan:.d8Pan,mix:.d8IsMixOn,dist:.d8DistOn,pcf:.d8PcfOn,comp:.d8CompOn,send:.d8DelaySend))
        units.advanced(by:3).initialize(to: UnitParameters(volume:.d9Volume,pan:.d9Pan,mix:.d9IsMixOn,dist:.d9DistOn,pcf:.d9PcfOn,comp:.d9CompOn,send:.d9DelaySend))
        for unit in 0..<4 { units[unit].distortion = WarmDistortion(sampleRate: sampleRate) }
        bass1=BassVoice(sampleRate:sampleRate);bass2=BassVoice(sampleRate:sampleRate)
        drums808=DrumMachine(unit:2,sampleRate:sampleRate,samples:samples);drums909=DrumMachine(unit:3,sampleRate:sampleRate,samples:samples)
        pcfL=PatternFilter(sampleRate:sampleRate);pcfR=PatternFilter(sampleRate:sampleRate)
        compressor=StereoCompressor(sampleRate:sampleRate);outputGuard=OutputGuard(sampleRate:sampleRate);delay=TempoDelay(sampleRate:sampleRate)
        for id in DSPParameter.allCases { parameters[id.storageIndex].set(id.defaultValue,frames:0) }
    }
    deinit {
        parameters.deinitialize(count:384);parameters.deallocate();rampIndices.deinitialize(count:384);rampIndices.deallocate()
        units.deinitialize(count:4);units.deallocate()
    }
    @inline(__always) public func currentValue(_ id: DSPParameter) -> Float { parameters[id.storageIndex].current }
    public func setParameter(_ id: DSPParameter, value: Float, rampFrames: UInt32 = 0) {
        guard let v=id.validated(value) else { return }
        let active = v > 0.5
        if id == .fxDistOn && active != (currentValue(id) > 0.5) { for unit in 0..<4 { units[unit].distortion.reset() } }
        for unit in 0..<4 where id == units[unit].dist && active != (currentValue(id) > 0.5) { units[unit].distortion.reset() }
        if id == .fxPcfOn && active != (currentValue(id) > 0.5) { pcfL.reset(); pcfR.reset() }
        if active {
            for unit in 0..<4 {
                if id == units[unit].comp { for other in 0..<4 where other != unit { assign(units[other].comp,0,0) };assign(.fxMasterCompOn,0,0) }
            }
            if id == .fxMasterCompOn { for unit in 0..<4 { assign(units[unit].comp,0,0) } }
        }
        if id == .fxDelayOn && v == 0 && currentValue(.fxDelayOn) != 0 { delay.reset() }
        assign(id,v,id.isDiscrete ? 0 : rampFrames)
    }
    private func assign(_ id: DSPParameter,_ value: Float,_ frames: UInt32) {
        let index=id.storageIndex
        if parameters[index].remaining == 0 && frames>0 {
            // A previous ramp cancelled this block may still occupy an index until next advance.
            var exists=false;for i in 0..<rampCount { if rampIndices[i] == index { exists=true;break } }
            if !exists { rampIndices[rampCount]=index;rampCount+=1 }
        }
        parameters[index].set(value,frames:frames)
    }
    @inline(__always) private func advanceRamps() {
        var i=0
        while i<rampCount {
            let index=rampIndices[i];parameters[index].advance()
            if parameters[index].remaining == 0 { rampCount-=1;rampIndices[i]=rampIndices[rampCount] }
            else { i+=1 }
        }
    }
    public func state() -> EngineState {
        var values:[UInt64:Float]=[:]
        for id in DSPParameter.allCases { values[id.rawValue]=parameters[id.storageIndex].target }
        return EngineState(parameters:values)
    }
    public func restore(_ state: EngineState) throws {
        try state.validate() // Transactional validation before any state change.
        reset();rampCount=0
        for id in DSPParameter.allCases { assign(id,id.defaultValue,0) }
        for (address,value) in state.parameters { assign(DSPParameter(rawValue:address)!,value,0) }
    }
    public func reset() {
        silenceSources();delay.reset();pcfL.reset();pcfR.reset();pcfEnvelope.reset();compressor.reset();outputGuard.reset()
        sampleTime=0;controlCounter=0
    }
    public func silenceSources() {
        bass1.reset();bass2.reset();drums808.reset();drums909.reset()
        for unit in 0..<4 { units[unit].distortion.reset() }
    }
    public func chokeHiHats(unit: UInt8) { if unit==2 { drums808.chokeHiHats() };if unit==3 { drums909.chokeHiHats() } }
    public func pauseWithSlide(unit: UInt8, note: UInt8) {
        if unit==0 { bass1.pauseWithSlide(note:note) };if unit==1 { bass2.pauseWithSlide(note:note) }
    }
    public func noteOff(unit: UInt8, note: UInt8? = nil) { if unit==0 { bass1.noteOff(note:note) };if unit==1 { bass2.noteOff(note:note) } }
    public func apply(_ event: DSPEvent) {
        switch event.kind {
        case .parameter:
            if let id=DSPParameter(rawValue:event.parameter) { setParameter(id,value:event.value,rampFrames:event.duration) }
        case .noteOn:
            if event.unit==0 { bass1.noteOn(note:event.note,velocity:event.value,accent:event.flags&1 != 0,slide:event.flags&2 != 0) }
            if event.unit==1 { bass2.noteOn(note:event.note,velocity:event.value,accent:event.flags&1 != 0,slide:event.flags&2 != 0) }
        case .noteOff: noteOff(unit:event.unit,note:event.note)
        case .pitchBend: if event.unit==0 { bass1.pitchBend=max(-1,min(1,event.value)) };if event.unit==1 { bass2.pitchBend=max(-1,min(1,event.value)) }
        case .allNotesOff:
            if event.unit < 4 { units[Int(event.unit)].distortion.reset() }
            if event.unit==0 { bass1.reset() };if event.unit==1 { bass2.reset() };if event.unit==2 { drums808.reset() };if event.unit==3 { drums909.reset() }
        case .drum:
            let instrument=event.flags&1 != 0 ? Int(event.note) : Self.gmInstrument(note:event.note,unit:event.unit)
            triggerDrum(unit:event.unit,instrument:instrument,velocity:event.value)
        case .step: break // Sequencer timing belongs to the host; notes and triggers are explicit events.
        }
    }
    public static func gmInstrument(note: UInt8,unit: UInt8) -> Int {
        switch note {
        case 35,36:return 1;case 38,40:return 2;case 41,43:return 3;case 45,47:return 4;case 48,50:return 5
        case 37:return 6;case 39:return 7;case 42:return unit==2 ? 11 : 8;case 46:return unit==2 ? 10 : 9
        case 49,57:return unit==2 ? 9 : 10;case 51,59:return unit==2 ? 8 : 11;case 56 where unit==2:return 8
        default:return 0
        }
    }
    private func triggerDrum(unit: UInt8,instrument: Int,velocity: Float) {
        guard (1...11).contains(instrument) else { return }
        var level:Float=0.75,tune:Float=0.5,decay:Float=0.5,tone:Float=1,variant=false
        if unit==2 {
            switch instrument {
            case 1:level=currentValue(.d8BdLevel);decay=currentValue(.d8BdDecay);tone=0.05+currentValue(.d8BdTone)*0.95
            case 2:level=currentValue(.d8SdLevel);tune=currentValue(.d8SdTune)
            case 3:level=currentValue(.d8LtLevel);tune=currentValue(.d8LtTune);variant=currentValue(.d8LtIsConga)>0.5
            case 4:level=currentValue(.d8MtLevel);tune=currentValue(.d8MtTune);variant=currentValue(.d8MtIsConga)>0.5
            case 5:level=currentValue(.d8HtLevel);tune=currentValue(.d8HtTune);variant=currentValue(.d8HtIsConga)>0.5
            case 6:level=currentValue(.d8RsLevel);variant=currentValue(.d8RsIsClaves)>0.5
            case 7:level=currentValue(.d8CpLevel);variant=currentValue(.d8CpIsMaracas)>0.5
            case 8:level=currentValue(.d8CbLevel)
            case 9:level=currentValue(.d8CyLevel);decay=currentValue(.d8CyDecay);tone=0.05+currentValue(.d8CyTone)*0.95
            case 10:level=currentValue(.d8OhLevel);decay=currentValue(.d8OhDecay)
            default:level=currentValue(.d8ChLevel)
            }
            drums808.trigger(instrument:instrument,velocity:velocity*level,tune:tune,decay:decay,tone:tone,variant:variant,snappy:currentValue(.d8SdSnappy))
        } else if unit==3 {
            switch instrument {
            case 1:level=currentValue(.d9BdLevel);tune=currentValue(.d9Bdtune);decay=currentValue(.d9BdDecay);tone=0.3+currentValue(.d9BdAttack)*0.7
            case 2:level=currentValue(.d9SdLevel);tune=currentValue(.d9SdTune);tone=0.1+currentValue(.d9SdTone)*0.9
            case 3:level=currentValue(.d9LtLevel);tune=currentValue(.d9LtTune);decay=currentValue(.d9LtDecay)
            case 4:level=currentValue(.d9MtLevel);tune=currentValue(.d9MtTune);decay=currentValue(.d9MtDecay)
            case 5:level=currentValue(.d9HtLevel);tune=currentValue(.d9HtTune);decay=currentValue(.d9HtDecay)
            case 6:level=currentValue(.d9RsLevel)
            case 7:level=currentValue(.d9CpLevel)
            case 8:level=currentValue(.d9HhLevel);decay=currentValue(.d9ChDecay)
            case 9:level=currentValue(.d9HhLevel);decay=currentValue(.d9OhDecay)
            case 10:level=currentValue(.d9CcLevel);tune=currentValue(.d9CcTune)
            default:level=currentValue(.d9RcLevel);tune=currentValue(.d9RcTune)
            }
            drums909.trigger(instrument:instrument,velocity:velocity*level,tune:tune,decay:decay,tone:tone,snappy:currentValue(.d9SdSnappy))
        }
    }
    private func valid(_ event: DSPEvent,frames: Int) -> Bool {
        guard event.sampleOffset<frames,event.value.isFinite,event.unit<4,event.note<128 else { return false }
        switch event.kind {
        case .parameter:return DSPParameter(rawValue:event.parameter)?.validated(event.value) != nil
        case .noteOn,.pitchBend:return event.unit<2
        case .drum:return event.unit>=2 && (event.flags&1 == 0 || (1...11).contains(event.note))
        default:return true
        }
    }
    public func render(frameCount: Int,left: UnsafeMutablePointer<Float>,right: UnsafeMutablePointer<Float>,events: UnsafeBufferPointer<DSPEvent> = UnsafeBufferPointer(start:nil,count:0)) -> RenderStats {
        guard frameCount>=0,frameCount<=maxFrames else {
            if frameCount>0 { left.update(repeating:0,count:frameCount);right.update(repeating:0,count:frameCount) }
            return RenderStats(status:.invalidBuffer,peakLeft:0,peakRight:0,guardGain:outputGuard.gain)
        }
        var previous:UInt32=0
        guard events.count<=1024 else { left.update(repeating:0,count:frameCount);right.update(repeating:0,count:frameCount);return RenderStats(status:.invalidEvents,peakLeft:0,peakRight:0,guardGain:outputGuard.gain) }
        for event in events {
            guard valid(event,frames:frameCount),event.sampleOffset>=previous else {
                left.update(repeating:0,count:frameCount);right.update(repeating:0,count:frameCount)
                return RenderStats(status:.invalidEvents,peakLeft:0,peakRight:0,guardGain:outputGuard.gain)
            }
            previous=event.sampleOffset
        }
        var index=0,peakL:Float=0,peakR:Float=0
        for frame in 0..<frameCount {
            while index<events.count && events[index].sampleOffset==frame { apply(events[index]);index+=1 }
            let sample=processSample()
            left[frame]=sample.0;right[frame]=sample.1;peakL=max(peakL,abs(sample.0));peakR=max(peakR,abs(sample.1))
        }
        return RenderStats(status:.ok,peakLeft:peakL,peakRight:peakR,guardGain:outputGuard.gain)
    }
    /// Single-sample entry for a validated host sequencer; includes ramps and render time.
    @inline(__always) public func processSample() -> (Float,Float) {
        let result=renderSample();advanceRamps();sampleTime &+= 1;return result
    }
    @inline(__always) private func renderSample() -> (Float,Float) {
        let s1=bass1.render(cutoff:currentValue(.s1Cutoff),resonance:currentValue(.s1Resonance),envMod:currentValue(.s1EnvMod),decay:currentValue(.s1Decay),accentAmount:currentValue(.s1Accent),waveform:currentValue(.s1Waveform)>0.5,tune:currentValue(.s1Tune))
        let s2=bass2.render(cutoff:currentValue(.s2Cutoff),resonance:currentValue(.s2Resonance),envMod:currentValue(.s2EnvMod),decay:currentValue(.s2Decay),accentAmount:currentValue(.s2Accent),waveform:currentValue(.s2Waveform)>0.5,tune:currentValue(.s2Tune))
        let d8=drums808.render(),d9=drums909.render()
        let pcfEnabled=currentValue(.fxPcfOn)>0.5,distEnabled=currentValue(.fxDistOn)>0.5,compEnabled=currentValue(.fxCompOn)>0.5
        let env=pcfEnvelope.advance(pattern:Int(currentValue(.fxPcfPattern)),tempo:Double(currentValue(.tempo)),decay:currentValue(.fxPcfDec),sampleRate:sampleRate)
        if controlCounter==0 { pcfCutoff=PCFEnvelope.cutoff(envelope:env,frequency:currentValue(.fxPcfFreq),amount:currentValue(.fxPcfAmt)) }
        controlCounter=(controlCounter+1)&15
        var sumL:Float=0,sumR:Float=0,sendL:Float=0,sendR:Float=0
        var routeCount = 0
        for unit in 0..<4 {
            let p = units[unit]
            if pcfEnabled && currentValue(p.pcf)>0.5 && currentValue(p.mix)>0.5 && currentValue(p.volume)>0 { routeCount += 1 }
        }
        var busL: Float = 0, busR: Float = 0
        for unit in 0..<4 {
            let raw = unit==0 ? s1 : unit==1 ? s2 : unit==2 ? d8 : d9
            let p=units[unit]
            let mono = units[unit].distortion.process(left: raw, right: raw,
                enabled: distEnabled && currentValue(p.dist)>0.5, amount: currentValue(.fxDistAmount),
                shape: currentValue(.fxDistShape), table: distortion).0
            let pan=currentValue(p.pan),gain:Float=0.35
            var l=mono*gain*min(1,2*(1-pan)),r=mono*gain*min(1,2*pan)
            let routed = pcfEnabled && currentValue(p.pcf)>0.5 && currentValue(p.mix)>0.5 && currentValue(p.volume)>0
            if routed && routeCount == 1 {
                l=pcfL.process(l,cutoff:pcfCutoff,q:currentValue(.fxPcfQ),bandpass:currentValue(.fxPcfIsBP)>0.5)
                r=pcfR.process(r,cutoff:pcfCutoff,q:currentValue(.fxPcfQ),bandpass:currentValue(.fxPcfIsBP)>0.5)
            }
            if compEnabled && currentValue(p.comp)>0.5 { (l,r)=compressor.process(left:l,right:r,threshold:currentValue(.fxCompThres),ratio:currentValue(.fxCompRatio)) }
            let fader=currentValue(p.volume)*currentValue(p.mix)
            l*=fader;r*=fader
            sendL+=l*currentValue(p.send);sendR+=r*currentValue(p.send)
            if routed && routeCount > 1 { busL+=l;busR+=r }
            else { sumL+=l;sumR+=r }
        }
        // Multiple sources: distortion -> source compressor/fader/send -> common
        // PCF. A single audible source retains the historical insert position.
        if routeCount > 1 {
            sumL += pcfL.process(busL,cutoff:pcfCutoff,q:currentValue(.fxPcfQ),bandpass:currentValue(.fxPcfIsBP)>0.5)
            sumR += pcfR.process(busR,cutoff:pcfCutoff,q:currentValue(.fxPcfQ),bandpass:currentValue(.fxPcfIsBP)>0.5)
        }
        if pcfEnabled && routeCount == 0 {
            // A muted bus is inaudible but its integrators must keep decaying;
            // freezing them would replay stale ringing when a source returns.
            _ = pcfL.process(0,cutoff:pcfCutoff,q:currentValue(.fxPcfQ),bandpass:currentValue(.fxPcfIsBP)>0.5)
            _ = pcfR.process(0,cutoff:pcfCutoff,q:currentValue(.fxPcfQ),bandpass:currentValue(.fxPcfIsBP)>0.5)
        }
        // Bypass transition invalidates the delay history; continue its timeline with silent input.
        let delayOn=currentValue(.fxDelayOn)>0.5
        let delayFrames=sampleRate*60/(Double(currentValue(.tempo))*4)*Double(currentValue(.fxDelaySteps))*(currentValue(.fxDelayIsTriplet)>0.5 ? 2/3 : 1)
        let delayed=delay.process(left:delayOn ? sendL : 0,right:delayOn ? sendR : 0,frames:delayFrames,feedback:delayOn ? currentValue(.fxDelayFeedback) : 0,pan:currentValue(.fxDelayPan))
        if delayOn { sumL+=delayed.0;sumR+=delayed.1 }
        let master=currentValue(.fxMasterVolume);sumL*=master;sumR*=master
        if compEnabled && currentValue(.fxMasterCompOn)>0.5 { (sumL,sumR)=compressor.process(left:sumL,right:sumR,threshold:currentValue(.fxCompThres),ratio:currentValue(.fxCompRatio)) }
        return outputGuard.process(left:sumL,right:sumR)
    }
}
