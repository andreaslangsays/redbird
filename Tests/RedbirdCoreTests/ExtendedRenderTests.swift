import XCTest
import RealtimeSupport
@testable import RedbirdCore

final class ExtendedRenderTests: XCTestCase {
    func testLongImmutableNotesSurviveSupersededSnapshotsAndLateCursor() throws {
        var model = TB303Pattern.empty()
        model.mode = .free; model.freeLengthBeats = 1800
        model.freeNotes = (0..<1000).map { .init(id: UInt32($0+1), midiNote: 48, startBeat: Double($0), durationBeats: 0.25) }
        let prepared = try FixedSynthPattern(pattern: model)
        XCTAssertEqual(prepared.storage.noteCount, 1000)
        withUnsafePointer(to:prepared.storage) { XCTAssertEqual(rt_synth_note($0,999).startBeat,999) }
        var rack = RackPatternSnapshot(), fixed = FixedPattern()
        fixed.setSynthLength(model)
        let id = PatternID(bank: 0, slot: 0)!
        rack.setPattern(fixed, unit: .tb303One, id: id)
        rack.setSynthPattern(prepared, unit: .tb303One, id: id)
        let mailbox = EngineMailbox()
        XCTAssertNotNil(mailbox.publishPatternSnapshot(rack))
        let first = try XCTUnwrap(mailbox.claimSnapshot())
        let destination = try XCTUnwrap(rt_rack_create()); defer { rt_rack_destroy(destination) }
        rt_copy_rack(destination, first.pointer); mailbox.releaseSnapshot(first.token)
        let scheduler = SynthPatternScheduler()
        scheduler.beginPattern(unit: 0, pattern: rt_synth_pattern(destination, 0, 0)!, startBeat: 0, durationBeats: 1800)
        for _ in 0..<30 { XCTAssertNotNil(mailbox.publishPatternSnapshot(RackPatternSnapshot())) }
        rt_notes_collect()
        var onCount = 0
        while let event = scheduler.popNextEvent(unit: 0) { if event.kind == .noteOn { onCount += 1 }; if event.beat > 999 { break } }
        XCTAssertEqual(onCount,1000)
    }
    func testStepSixtyFourAndPerUnitWrap() {
        var rack = RackPatternSnapshot()
        var p = FixedPattern(length:64);p.setHit(instrument:1,step:63,value:2)
        rack.setPattern(p,unit:.tr808,id:PatternID(bank:0,slot:0)!)
        let cursor = PatternPlayback()
        for step in 0..<129 {
            let result = withUnsafePointer(to:rack.storage) { cursor.beginStep(rack:$0,unit:2) }
            XCTAssertEqual(result.step,step%64)
            XCTAssertEqual(rt_hit(result.pattern,1,UInt32(result.step)),step%64==63 ? 2:0)
        }
    }
    func testSchedulerHandlesMoreThan128BindingsAndLastNoteOff() throws {
        var p = TB303Pattern.empty();p.mode = .free;p.freeLengthBeats=1800
        p.freeNotes=(0..<300).map{.init(id:UInt32($0+1),midiNote:48,startBeat:Double($0),durationBeats:0.2)}
        let fixed=try FixedSynthPattern(pattern:p),scheduler=SynthPatternScheduler()
        withUnsafePointer(to:fixed.storage){scheduler.beginPattern(unit:0,pattern:$0,startBeat:0,durationBeats:1800)}
        for _ in 0..<300 {
            let on=try XCTUnwrap(scheduler.popNextEvent(unit:0));XCTAssertEqual(on.kind,.noteOn)
            scheduler.bindToken(unit:0,noteID:on.noteID,token:UInt64(on.noteID))
            let off=try XCTUnwrap(scheduler.popNextEvent(unit:0));XCTAssertEqual(off.kind,.noteOff)
            XCTAssertEqual(scheduler.token(unit:0,noteID:off.noteID),UInt64(off.noteID))
        }
    }
}

extension ExtendedRenderTests {
    func testAudioOwnedRecordingLimitStopsAtExactSampleAndRewindRestoresBudget() throws {
        let samples = try RenderKernelTests.samples()
        let adapter = try CxxDirectAdapter(sampleRate:22050,maxFrames:512,samples:samples,recordingLimitSeconds:0.01)
        var rack=RackPatternSnapshot(), l=[Float](repeating:0,count:512),r=l
        adapter.setRecordingArmed(true); adapter.start()
        _=adapter.render(frameCount:512,left:&l,right:&r,rack:&rack.storage,playing:true,bpm:120,shuffle:0)
        XCTAssertTrue(adapter.recordingLimitReached)
        XCTAssertEqual(adapter.recordingSeconds,221.0/22050,accuracy:1e-12)
        let beat=adapter.activeSynthBeat(unit:0)
        adapter.setRecordingArmed(false);adapter.setRecordingArmed(true)
        _=adapter.render(frameCount:512,left:&l,right:&r,rack:&rack.storage,playing:true,bpm:240,shuffle:0)
        XCTAssertEqual(adapter.activeSynthBeat(unit:0),beat)
        XCTAssertEqual(adapter.recordingSeconds,221.0/22050,accuracy:1e-12)
        adapter.rewind();adapter.start()
        _=adapter.render(frameCount:64,left:&l,right:&r,rack:&rack.storage,playing:true,bpm:120,shuffle:0)
        XCTAssertFalse(adapter.recordingLimitReached);XCTAssertEqual(adapter.recordingSeconds,64.0/22050,accuracy:1e-12)
    }
    func testFreeAcidBassPlaysBeyondOriginalSixteenStepBoundary() throws {
        let adapter=try CxxDirectAdapter(sampleRate:22050,maxFrames:1024,samples:RenderKernelTests.samples())
        var p=TB303Pattern.empty();p.mode = .free;p.freeLengthBeats=8
        p.freeNotes=[.init(id:1,midiNote:48,startBeat:5,durationBeats:0.5)]
        var rack=RackPatternSnapshot(),fixed=FixedPattern();fixed.setSynthLength(p)
        let id=PatternID(bank:0,slot:0)!
        rack.setPattern(fixed,unit:.tb303One,id:id);rack.setSynthPattern(try FixedSynthPattern(pattern:p),unit:.tb303One,id:id)
        adapter.start();var l=[Float](repeating:0,count:1024),r=l,audible=false
        for offset in stride(from:0,to:64000,by:1024) {
            _=adapter.render(frameCount:1024,left:&l,right:&r,rack:&rack.storage,playing:true,bpm:120,shuffle:0)
            if offset<54000 {XCTAssertTrue(l.allSatisfy{$0==0})}
            if offset>55000 && l.contains(where:{abs($0)>0.00001}){audible=true}
        }
        XCTAssertTrue(audible)
    }
}

extension ExtendedRenderTests {
    func testMovingSoundingNoteIntoFutureReleasesOldTokenImmediately() throws {
        var p=TB303Pattern.empty();p.mode = .free;p.freeLengthBeats=8
        p.freeNotes=[.init(id:1,midiNote:48,startBeat:0,durationBeats:7)]
        let original=try FixedSynthPattern(pattern:p),scheduler=SynthPatternScheduler()
        withUnsafePointer(to:original.storage){scheduler.beginPattern(unit:0,pattern:$0,startBeat:0,durationBeats:8)}
        _=scheduler.popNextEvent(unit:0);scheduler.bindToken(unit:0,noteID:1,token:99)
        p.freeNotes=[.init(id:1,midiNote:48,startBeat:4,durationBeats:3)]
        let changed=try FixedSynthPattern(pattern:p);var released:[UInt64]=[]
        withUnsafePointer(to:changed.storage){scheduler.replacePattern(unit:0,pattern:$0,startBeat:0,durationBeats:8,elapsed:2){released.append($0)}}
        XCTAssertEqual(released,[99])
    }
    func testRecordingBudgetIncludesPlaybackWhileRecIsOffAndUnarmedPlayStillWorks() throws {
        let a=try CxxDirectAdapter(sampleRate:22050,maxFrames:512,samples:RenderKernelTests.samples(),recordingLimitSeconds:0.02)
        var rack=RackPatternSnapshot(),l=[Float](repeating:0,count:512),r=l
        a.start();a.setRecordingArmed(true)
        _=a.render(frameCount:100,left:&l,right:&r,rack:&rack.storage,playing:true,bpm:120,shuffle:0)
        a.setRecordingArmed(false)
        _=a.render(frameCount:100,left:&l,right:&r,rack:&rack.storage,playing:true,bpm:120,shuffle:0)
        a.setRecordingArmed(true)
        _=a.render(frameCount:250,left:&l,right:&r,rack:&rack.storage,playing:true,bpm:240,shuffle:0)
        XCTAssertTrue(a.recordingLimitReached)
        XCTAssertEqual(a.recordingSeconds,0.02,accuracy:1e-12)
        a.setRecordingArmed(false);a.start()
        _=a.render(frameCount:64,left:&l,right:&r,rack:&rack.storage,playing:true,bpm:120,shuffle:0)
        XCTAssertGreaterThan(a.activeSynthBeat(unit:0),0)
    }
    func testDeletingHeldFreeAcidBassReleasesItsVoice() throws {
        let samples=try RenderKernelTests.samples()
        let a=try CxxDirectAdapter(sampleRate:22050,maxFrames:1024,samples:samples)
        let reference=try CxxDirectAdapter(sampleRate:22050,maxFrames:1024,samples:samples)
        var p=TB303Pattern.empty();p.mode = .free;p.freeLengthBeats=8;p.freeNotes=[.init(id:1,midiNote:48,startBeat:0,durationBeats:7)]
        let id=PatternID(bank:0,slot:0)!
        func makeRack(_ pattern:TB303Pattern,revision:UInt64)throws->RackPatternSnapshot{
            var rack=RackPatternSnapshot(),fixed=FixedPattern(revision:revision);fixed.setSynthLength(pattern)
            rack.setPattern(fixed,unit:.tb303One,id:id);rack.setSynthPattern(try FixedSynthPattern(pattern:pattern),unit:.tb303One,id:id);return rack
        }
        var rack=try makeRack(p,revision:0),other=rack
        var l=[Float](repeating:0,count:1024),r=l,e=l,er=l;a.start();reference.start()
        _=a.render(frameCount:1024,left:&l,right:&r,rack:&rack.storage,playing:true,bpm:120,shuffle:0)
        _=reference.render(frameCount:1024,left:&e,right:&er,rack:&other.storage,playing:true,bpm:120,shuffle:0)
        XCTAssertEqual(l,e)
        p.freeNotes=[];rack=try makeRack(p,revision:1)
        p.mode = .pattern;other=try makeRack(p,revision:1)
        _=a.render(frameCount:1024,left:&l,right:&r,rack:&rack.storage,playing:true,bpm:120,shuffle:0)
        _=reference.render(frameCount:1024,left:&e,right:&er,rack:&other.storage,playing:true,bpm:120,shuffle:0)
        XCTAssertEqual(l,e,"Deleting a free note must release like leaving its free mode")
    }
}
