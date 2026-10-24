import SwiftUI

/// Observe tempo separately: nested clock changes do not invalidate AudioEngine.
@MainActor struct RackEffectsHost: View {
    @ObservedObject private var engine: AudioEngine
    @ObservedObject private var clock: SequencerClock

    init(engine: AudioEngine) {
        self.engine = engine
        self.clock = engine.clock
    }

    var body: some View {
        RackEffectsPanel(state: engine.fxState, meter: engine.vuMeter,
                         backend: engine.soundEngineBackend, bpm: clock.bpm, sampleRate: engine.outputSampleRate)
    }
}
