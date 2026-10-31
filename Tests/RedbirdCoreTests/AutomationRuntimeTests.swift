import XCTest
import AudioToolbox
@testable import RedbirdCore

final class AutomationRuntimeTests: XCTestCase {
    private func rig(loop: Bool = false) throws -> RenderKernel {
        let k=RenderKernel(backend:.cxxDirect)
        try k.prepare(configuration:.init(sampleRate:48000,maxFrames:512),samples:RenderKernelTests.samples())
        var rack=RackPatternSnapshot();var p=FixedPattern(length:16)
        for step in 0..<16 { p.setStep(step,midiNote:48,accent:true,slide:false,rest:false) }
        rack.setPattern(p,unit:.tb303One,id:PatternID(bank:0,slot:0)!)
        rack.setSongArrangement(.init(tracks:[[.init(id:1,pattern:0,startBeat:0,durationBeats:1)],[],[],[]],mode:.song,loop:loop))
        _=k.mailbox.publishPatternSnapshot(rack)
        _=k.mailbox.trySubmit(.init(kind:1,parameter:ParameterID.tempo.rawValue,value:120))
        return k
    }
    private func output(_ k:RenderKernel,frames:Int,block:Int=512)->[Float] {
        var result=[Float]();var l=Array(repeating:Float(0),count:block),r=l
        for start in stride(from:0,to:frames,by:block) { let n=min(block,frames-start);k.render(frameCount:n,left:&l,right:&r);result+=l.prefix(n) }
        return result
    }
    private func publish(_ k:RenderKernel,points:[SongAutomationPoint],parameter:ParameterID = .fxMasterVolume,base:Float=1,armed:UInt8=0) throws {
        var doc=SongAutomationDocument();let owner=parameter.automationOwner!.rawValue
        doc.tracks[owner].enabled=true;doc.tracks[owner].lanes=[.init(address:parameter.automationAddress!,baseValue:base,points:points)]
        try k.automationRuntime.configure(enabledMask:31,armedMask:armed,documentGeneration:1)
        try k.automationRuntime.publishBank(k.automationRuntime.prepareBank(document:doc,documentGeneration:1,revision:1,committedTakeIDs:[0,0,0,0,0]))
    }
    func testPlaybackMatchesManualExactSampleSoundAndBlockPartitions() throws {
        // At 120 BPM/48k the switch falls at sample 257, inside every tested block.
        let beat=257.0/24000
        let manual=try rig();manual.applyHostEvent(.init(kind:1,parameter:ParameterID.fxMasterVolume.rawValue,value:1,source:.restore));_ = manual.mailbox.trySubmit(.play(generation:manual.mailbox.transportGeneration))
        var expected=output(manual,frames:257)
        manual.applyHostEvent(.init(kind:1,parameter:ParameterID.fxMasterVolume.rawValue,value:0))
        expected+=output(manual,frames:1024-257)
        XCTAssertGreaterThan(expected.prefix(257).map(abs).max() ?? 0,0.00001)
        for block in [64,128,512] {
            let k=try rig();try publish(k,points:[.init(beat:beat,value:0)])
            _=k.mailbox.trySubmit(.play(generation:k.mailbox.transportGeneration))
            let actual=output(k,frames:1024,block:block)
            XCTAssertEqual(actual.count,expected.count)
            XCTAssertNil(actual.indices.first(where:{actual[$0] != expected[$0]}),"First differing output sample, block \(block)")
        }
    }
    func testCaptureUsesAppliedBeatAndIgnoresPlaybackAndRestore() throws {
        let k=try rig();try publish(k,points:[],parameter:.s1Cutoff,base:0.5,armed:1)
        _=k.mailbox.trySubmit(.play(generation:k.mailbox.transportGeneration));_=output(k,frames:300)
        k.applyHostEvent(.init(kind:1,parameter:ParameterID.s1Cutoff.rawValue,value:0.7,source:.playback))
        k.applyHostEvent(.init(kind:1,parameter:ParameterID.s1Cutoff.rawValue,value:0.8,source:.restore))
        k.applyHostEvent(.init(kind:1,parameter:ParameterID.s1Cutoff.rawValue,value:0.9))
        _=output(k,frames:64);k.mailbox.requestStop();_=output(k,frames:64)
        let status=try XCTUnwrap(k.automationRuntime.readStatus());var events=Array(repeating:AutomationCaptureEvent(),count:16)
        let n=events.withUnsafeMutableBufferPointer { k.automationRuntime.drainCapture(into:$0,through:status.completedBlockSequence) }
        XCTAssertEqual(n,3);XCTAssertEqual(events[1].kind,.point);XCTAssertEqual(events[1].beat,300.0/24000,accuracy:1e-10)
        XCTAssertEqual(events[1].baseValue,0.8);XCTAssertEqual(events[1].value,0.9);XCTAssertEqual(events[2].reason,.stop)
    }
    func testArmedLoopStopsAtFirstSongEndAndUntouchedOwnersHaveNoTake() throws {
        let k=try rig(loop:true);try publish(k,points:[],armed:31)
        _=k.mailbox.trySubmit(.play(generation:k.mailbox.transportGeneration));_=output(k,frames:25000)
        XCTAssertFalse(k.telemetry?.isPlaying ?? true)
        let status=try XCTUnwrap(k.automationRuntime.readStatus());XCTAssertEqual(status.beat,1,accuracy:1e-9);XCTAssertEqual(status.armedMask,0);XCTAssertEqual(status.pendingMask,0)
    }
    func testAUHostOffsetCapturesOnceAcrossBussesAndChangesAudibleSample() throws {
        let helper=AudioUnitRenderTests(),au=try helper.unit()
        defer { au.deallocateRenderResources() }
        var rack=RackPatternSnapshot();var pattern=FixedPattern()
        for step in 0..<16 { pattern.setStep(step,midiNote:48,accent:true,slide:false,rest:false) }
        rack.setPattern(pattern,unit:.tb303One,id:PatternID(bank:0,slot:0)!)
        rack.setSongArrangement(.init(tracks:[[.init(id:1,pattern:0,startBeat:0,durationBeats:4)],[],[],[]],mode:.song))
        _=au.kernel.mailbox.publishPatternSnapshot(rack)
        _=helper.render(au,frames:1)
        au.kernel.applyHostEvent(.init(kind:1,parameter:ParameterID.fxMasterVolume.rawValue,value:1,source:.restore))
        au.kernel.applyHostEvent(.init(kind:1,parameter:ParameterID.tempo.rawValue,value:120,source:.restore))
        try au.automationRuntime.configure(enabledMask:31,armedMask:16,documentGeneration:1)
        _=au.kernel.mailbox.trySubmit(.play(generation:au.kernel.mailbox.transportGeneration))
        var event=AURenderEvent();event.parameter.eventType = .parameter
        event.parameter.eventSampleTime=129;event.parameter.parameterAddress=ParameterID.fxMasterVolume.audioUnitAddress;event.parameter.value=0
        let audio=withUnsafePointer(to:&event) { helper.render(au,sampleTime:1,event:$0) }
        _=withUnsafePointer(to:&event) { helper.render(au,sampleTime:1,bus:1,event:$0) }
        XCTAssertGreaterThan(audio.prefix(128).map(abs).max() ?? 0,0.00001)
        XCTAssertTrue(audio.dropFirst(128).allSatisfy{$0==0})
        au.kernel.mailbox.requestStop();_=helper.render(au,sampleTime:257)
        let status=try XCTUnwrap(au.automationRuntime.readStatus())
        var events=Array(repeating:AutomationCaptureEvent(),count:32)
        let n=events.withUnsafeMutableBufferPointer { au.automationRuntime.drainCapture(into:$0,through:status.completedBlockSequence) }
        let points=events.prefix(n).filter{$0.kind == .point}
        XCTAssertEqual(points.count,1)
        XCTAssertEqual(try XCTUnwrap(points.first).beat,128*120/(60*au.kernel.preparedSampleRate),accuracy:1e-10)
        XCTAssertEqual(points.first?.parameter,ParameterID.fxMasterVolume.rawValue)
    }

}
