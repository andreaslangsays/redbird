import Combine
import RedbirdCore

@MainActor extension AudioEngine {
    var persistedSongArrangement: SongArrangement? {
        songState.arrangement == SongArrangement() ? nil : songState.arrangement
    }
    func bindSong() {
        songState.$arrangement.dropFirst(audioUnitHost == nil ? 0 : 1)
            .removeDuplicates().sink { [weak self] arrangement in
                guard let self, !self.suppressAUParameterFeedback else { return }
                self.controller.publishSongArrangement(arrangement == SongArrangement() ? nil : arrangement)
            }.store(in: &cancellables)
    }
    func openSongPattern(unit: Int, pattern: Int) {
        guard (0..<4).contains(unit), (0..<32).contains(pattern) else { return }
        switch unit {
        case 0: synth1State.selectedBank = pattern / 8; synth1State.selectedPatternInBank = pattern % 8
        case 1: synth2State.selectedBank = pattern / 8; synth2State.selectedPatternInBank = pattern % 8
        case 2: tr808State.selectedBank = pattern / 8; tr808State.selectedPatternInBank = pattern % 8
        default: tr909State.selectedBank = pattern / 8; tr909State.selectedPatternInBank = pattern % 8
        }
        songState.requestSourceEditor(unit: unit)
    }
}
