import SwiftUI
import Combine

/// Each LED observes its Boolean state, so a running step invalidates only old/new LEDs.
@MainActor final class PlaybackLEDObserver: ObservableObject {
    @Published private(set) var isOn = false
    private var subscription: AnyCancellable?
    init(playback:PlaybackIndicator,step:Int) {
        subscription=playback.$step.combineLatest(playback.$isPlaying)
            .map { current,playing in playing && current == step }
            .removeDuplicates()
            .sink { [weak self] value in
                guard let self,self.isOn != value else { return }
                self.isOn=value
            }
    }
}
@MainActor public struct PlaybackLED: View {
    @StateObject private var observer: PlaybackLEDObserver
    let step: Int, color: LEDColor, diameter: CGFloat
    init(playback:PlaybackIndicator,step:Int,color:LEDColor,diameter:CGFloat) {
        self.step=step;self.color=color;self.diameter=diameter
        _observer=StateObject(wrappedValue:PlaybackLEDObserver(playback:playback,step:step))
    }
    public var body: some View {
        RetroLED(isOn:observer.isOn,color:color,diameter:diameter)
            .transaction { $0.animation=nil }
            .accessibilityLabel("Wiedergabeschritt \(step+1)")
            .accessibilityValue(observer.isOn ? "aktiv" : "inaktiv")
    }
}
/// Legacy consumers subscribe only to step changes, never the fine free playhead.
@MainActor final class LegacyPlaybackObserver: ObservableObject {
    @Published private(set) var step = 0
    @Published private(set) var pattern = 0
    @Published private(set) var isPlaying = false
    private var subscription: AnyCancellable?
    init(_ playback: PlaybackIndicator) {
        subscription = playback.$step.combineLatest(playback.$pattern, playback.$isPlaying)
            .sink { [weak self] step, pattern, playing in
                guard let self else { return }
                if self.step != step { self.step = step }
                if self.pattern != pattern { self.pattern = pattern }
                if self.isPlaying != playing { self.isPlaying = playing }
            }
    }
}
struct LiveBassKeyboard: View {
    let state: TB303State
    @StateObject private var presentation: RackPresentationObserver
    @StateObject private var playback: LegacyPlaybackObserver
    let onSelectNote: (Int) -> Void
    init(state:TB303State,playback:PlaybackIndicator,onSelectNote:@escaping (Int)->Void) {
        self.state=state;self.onSelectNote=onSelectNote
        _playback=StateObject(wrappedValue:LegacyPlaybackObserver(playback))
        _presentation=StateObject(wrappedValue:RackPresentationObserver.bass(state))
    }
    var body: some View {
        let _ = presentation
        let active: Int = {
            if playback.isPlaying,state.patterns.indices.contains(playback.pattern) {
                let p=state.patterns[playback.pattern]
                if p.steps.indices.contains(playback.step) { let s=p.steps[playback.step];return s.isRest ? -1 : s.note }
                return -1
            }
            return state.currentEditStep.isRest ? -1 : state.currentEditStep.note
        }()
        MiniKeyboard(activeNoteIndex:active,onSelectNote:onSelectNote)
            .transaction { $0.animation=nil }
    }
}
struct ShuffleButton: View {
    @ObservedObject var clock: SequencerClock
    var body: some View {
        StepKeyButton(label:"",isLedOn:clock.shuffle>0.01,width:14,height:12) {
            clock.shuffle=clock.shuffle>0.01 ? 0 : 0.5
        }
    }
}
