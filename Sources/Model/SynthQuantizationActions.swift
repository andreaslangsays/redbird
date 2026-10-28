import Combine
import RedbirdCore

/// Editor-local single-action history; subsequent publications invalidate the token.
@MainActor final class SynthQuantizationActions: ObservableObject {
    @Published private(set) var canUndo = false
    private let state: TB303State
    private var before: TB303Pattern?
    private var after: TB303Pattern?
    private var applying = false
    private var subscriptions = Set<AnyCancellable>()

    init(state: TB303State) {
        self.state = state
        state.$patterns.dropFirst().sink { [weak self] _ in
            guard let self, !self.applying else { return }
            self.selectionChanged()
        }.store(in: &subscriptions)
        state.$selectedBank.removeDuplicates().dropFirst().sink { [weak self] _ in
            self?.selectionChanged()
        }.store(in: &subscriptions)
        state.$selectedPatternInBank.removeDuplicates().dropFirst().sink { [weak self] _ in
            self?.selectionChanged()
        }.store(in: &subscriptions)
    }

    func quantize(selectedNoteID: UInt32?, quantizeLengths: Bool) {
        let original = state.currentPattern
        let updated = SynthQuantization.quantized(pattern: original, grid: state.snap, selectedNoteID: selectedNoteID, quantizeLengths: quantizeLengths)
        guard updated != original else { return }
        applying = true
        state.currentPattern = updated
        applying = false
        before = original
        after = updated
        canUndo = true
    }

    func undo() {
        guard canUndo, let before, state.currentPattern == after else { selectionChanged(); return }
        applying = true
        state.currentPattern = before
        applying = false
        selectionChanged()
    }

    func selectionChanged() {
        before = nil
        after = nil
        canUndo = false
    }
}
