import XCTest
import Combine
import AppKit
import RealtimeSupport
@testable import Redbird

@MainActor final class ControlIsolationTests: XCTestCase {
    func testSynthPlaybackPresentationDeduplicatesWhileExtraControlsStayLocal() {
        let state = TB303State()
        let panel = RackPresentationObserver.bass(state)
        var changes = 0
        let token = panel.objectWillChange.sink { changes += 1 }
        state.updateSynthPlayback(engine: .fm2, pattern: 0)
        let initial = changes
        for i in 0..<200 {
            state.attack = Float(i)/200; state.release = Float(i)/200
            state.sustain = Float(i)/200; state.shape = Float(i)/200
            state.spread = Float(i)/200; state.motion = Float(i)/200
            state.updateSynthPlayback(engine: .fm2, pattern: 0)
        }
        XCTAssertEqual(changes, initial)
        withExtendedLifetime(token) {}
    }
    func testNativeMeterRedrawsOnlyWhenVisibleSegmentsChange() {
        let meter=VUMeterState()
        let view=NativeMeterView(frame:NSRect(x:0,y:0,width:16,height:63))
        view.configure(kind:.master,enabled:true,scale:1)
        view.bind(to:meter)
        let initial=view.displayRevision
        meter.levelL=0.09
        let first=view.displayRevision
        XCTAssertGreaterThan(first,initial)
        meter.levelL=0.1
        XCTAssertEqual(view.displayRevision,first)
        meter.levelL=0.6
        XCTAssertGreaterThan(view.displayRevision,first)
        let changed=view.displayRevision
        meter.clipL=true
        XCTAssertGreaterThan(view.displayRevision,changed)
        view.configure(kind:.mini,enabled:false,scale:1)
        XCTAssertEqual(view.visibleMask,0)
    }
    func testPlaybackStepOnlyInvalidatesTheTwoChangingLEDs() {
        let playback=PlaybackIndicator()
        let leds=(0..<16).map { PlaybackLEDObserver(playback:playback,step:$0) }
        var changes=0
        let tokens=leds.map { $0.objectWillChange.sink { changes+=1 } }
        playback.update(position:.init(step:0,pattern:0),playing:true)
        XCTAssertEqual(changes,1)
        playback.update(position:.init(step:1,pattern:0),playing:true)
        XCTAssertEqual(changes,3)
        playback.update(position:.init(step:1,pattern:4),playing:true)
        XCTAssertEqual(changes,3)
        playback.update(position:.init(step:1,pattern:4),playing:false)
        XCTAssertEqual(changes,4)
        XCTAssertTrue(leds.allSatisfy { !$0.isOn })
        withExtendedLifetime(tokens) {}
    }
    func testPlayingDrumStepEditReachesNextBlockAndSoundsBeforePatternEnd() {
        let host=AudioEngine(startDevice:false,startPolling:false)
        defer { host.shutdown() }
        host.synth1State.isMixOn=false;host.synth2State.isMixOn=false;host.tr909State.isMixOn=false
        host.fxState.delayOn=false;host.clock.bpm=240
        host.tr808State.clearCurrentPattern();host.tr808State.selectedInstrument=1
        host.startPlayback()
        var firstL=[Float](repeating:0,count:1),firstR=firstL
        host.renderOffline(frameCount:1,left:&firstL,right:&firstR)
        var before=RTTelemetry();XCTAssertTrue(rt_read_telemetry(host.controller.mailbox.handle,&before))
        host.tr808State.toggleStepForSelectedInstrument(step:1)
        var ackL=[Float](repeating:0,count:64),ackR=ackL
        host.renderOffline(frameCount:64,left:&ackL,right:&ackR)
        var ack=RTTelemetry();XCTAssertTrue(rt_read_telemetry(host.controller.mailbox.handle,&ack))
        XCTAssertGreaterThan(ack.rackRevision,before.rackRevision)
        var left=[Float](repeating:0,count:3000),right=left
        host.renderOffline(frameCount:3000,left:&left,right:&right)
        XCTAssertGreaterThan(left.map(abs).max() ?? 0,0.001)
    }
    func testTwoThousandCutoffChangesUpdateOnlyTheirOwnControl() {
        let state = TB303State()
        let panel = RackPresentationObserver.bass(state)
        let cutoff = ParameterValueObserver(initial:state.cutoff,publisher:state.$cutoff.eraseToAnyPublisher())
        let resonance = ParameterValueObserver(initial:state.resonance,publisher:state.$resonance.eraseToAnyPublisher())
        var panelUpdates=0, cutoffUpdates=0, resonanceUpdates=0
        let a=panel.objectWillChange.sink { panelUpdates+=1 }
        let b=cutoff.objectWillChange.sink { cutoffUpdates+=1 }
        let c=resonance.objectWillChange.sink { resonanceUpdates+=1 }
        for i in 0..<2000 { state.cutoff=Float(i)/2000 }
        XCTAssertEqual(panelUpdates,0);XCTAssertEqual(resonanceUpdates,0);XCTAssertEqual(cutoffUpdates,2000)
        XCTAssertEqual(cutoff.value,state.cutoff)
        state.selectedPatternInBank=2
        XCTAssertEqual(panelUpdates,1)
        state.toggleAccentForCurrentStep()
        XCTAssertEqual(panelUpdates,2)
        withExtendedLifetime([a,b,c]) {}
    }
    func testDrumAndFXPanelsObserveSelectionAndSwitchesButNotContinuousLevels() {
        let d8=TR808State(), d9=TR909State(), fx=MasterFXState()
        let p8=RackPresentationObserver.drums808(d8),p9=RackPresentationObserver.drums909(d9),pf=RackPresentationObserver.effects(fx)
        var n8=0,n9=0,nf=0
        let a=p8.objectWillChange.sink { n8+=1 },b=p9.objectWillChange.sink { n9+=1 },c=pf.objectWillChange.sink { nf+=1 }
        for i in 0..<1000 { let v=Float(i)/1000;d8.bdLevel=v;d8.volume=v;d9.sdLevel=v;d9.volume=v;fx.pcfQ=v;fx.masterVolume=v }
        XCTAssertEqual(n8,0);XCTAssertEqual(n9,0);XCTAssertEqual(nf,0)
        d8.selectedPatternInBank=1;d9.selectedPatternInBank=2;fx.delayOn.toggle()
        XCTAssertEqual(n8,1);XCTAssertEqual(n9,1);XCTAssertEqual(nf,1)
        d8.ltIsConga.toggle();d9.flamButtonActive.toggle()
        XCTAssertEqual(n8,2);XCTAssertEqual(n9,2)
        withExtendedLifetime([a,b,c]) {}
    }
}
