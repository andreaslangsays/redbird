import Foundation
import Combine
import Darwin
import RedbirdCore

struct PlaybackFrame: Equatable {
    let positions: [UnitPlaybackPosition]
    let isPlaying: Bool
    let synthBeatPositions: [Double]
    init(positions: [UnitPlaybackPosition], isPlaying: Bool, synthBeatPositions: [Double] = [0, 0]) {
        self.positions = positions; self.isPlaying = isPlaying
        precondition(synthBeatPositions.count == 2)
        self.synthBeatPositions = synthBeatPositions
    }
    static let stopped = PlaybackFrame(positions: Array(repeating: UnitPlaybackPosition(step: 0, pattern: 0), count: 4), isPlaying: false)
}
private struct TimedPlayback {
    let deadline: Double
    var positions: [UnitPlaybackPosition]? = nil
    var beats: [Double]? = nil
}
/// UI-only bounded history. Display follows observed audio events, never a second musical clock.
final class PlaybackTimeline {
    private var history = [TimedPlayback?](repeating: nil, count: 64)
    private var read=0, write=0, count=0
    private var lastTick: UInt64?, lastBeatClock: UInt64?, generation: UInt64=0
    private var displayed = PlaybackFrame.stopped
    func reset() {
        read=0;write=0;count=0;lastTick=nil;lastBeatClock=nil;displayed = .stopped
        for index in history.indices { history[index]=nil }
    }
    private func enqueue(_ event: TimedPlayback) {
        if count == history.count { history[read]=nil;read=(read+1)%history.count;count-=1 }
        history[write]=event;write=(write+1)%history.count;count+=1
    }
    func update(_ t: EngineTelemetry, now: UInt64, ticksPerSecond: Double, outputLatency: Double, transportPlaying: Bool) -> PlaybackFrame {
        guard transportPlaying,t.isPlaying,t.hasTriggered,t.sampleRate>0 else { reset();return displayed }
        if generation != t.transportGeneration { reset();generation=t.transportGeneration }
        if lastTick != t.lastTickSampleClock {
            if !t.previousWasPlaying { reset() }
            lastTick=t.lastTickSampleClock
            let offset=(Double(t.lastTickSampleClock)-Double(t.blockStartSampleClock))/t.sampleRate
            let deadline=t.blockHostTime == 0 ? Double(now) : Double(t.blockHostTime)+(offset+max(0,outputLatency))*ticksPerSecond
            enqueue(TimedPlayback(deadline:deadline,positions:t.unitPositions))
        }
        if lastBeatClock != t.sampleClock {
            lastBeatClock = t.sampleClock
            let offset = (Double(t.sampleClock)-Double(t.blockStartSampleClock))/t.sampleRate
            let deadline = t.blockHostTime == 0 ? Double(now) : Double(t.blockHostTime)+(offset+max(0,outputLatency))*ticksPerSecond
            enqueue(TimedPlayback(deadline:deadline,beats:[t.synthBeatOne,t.synthBeatTwo]))
        }
        while count>0,let event=history[read],event.deadline<=Double(now) {
            displayed=PlaybackFrame(positions:event.positions ?? displayed.positions,isPlaying:true,synthBeatPositions:event.beats ?? displayed.synthBeatPositions)
            history[read]=nil;read=(read+1)%history.count;count-=1
        }
        return displayed
    }
}
@MainActor public final class PlaybackIndicator: ObservableObject {
    @Published public private(set) var beatPosition: Double = 0
    @Published public private(set) var step=0
    @Published public private(set) var pattern=0
    @Published public private(set) var isPlaying=false
    public func update(position: UnitPlaybackPosition, playing: Bool, beatPosition: Double = 0) {
        if self.beatPosition != beatPosition { self.beatPosition = beatPosition }
        if step != position.step { step=position.step }
        if pattern != position.pattern { pattern=position.pattern }
        if isPlaying != playing { isPlaying=playing }
    }
}
enum HostClock {
    static let ticksPerSecond: Double = {
        var info=mach_timebase_info_data_t();mach_timebase_info(&info)
        return 1_000_000_000*Double(info.denom)/Double(info.numer)
    }()
}
