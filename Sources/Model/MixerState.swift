import Combine
import RedbirdCore

@MainActor final class MixerState: ObservableObject {
    @Published var configuration: MixerConfiguration? = MixerConfiguration() {
        didSet { if configuration?.isValid == false { configuration=oldValue } }
    }
}
