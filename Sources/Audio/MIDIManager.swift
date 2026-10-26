import Foundation
import Combine
import RedbirdCore

@MainActor final class MIDIManager: ObservableObject {
    static let shared = MIDIManager()
    let rackLearn = RackMIDILearnSession()
    @Published private(set) var sources: [MIDIInputSource] = []
    @Published private(set) var connectedSourceName: String?
    @Published private(set) var lastMessage = "Noch keine MIDI-Nachricht"
    @Published private(set) var error: String?
    @Published private(set) var learningAddress: UInt32?
    private let input: CoreMIDIInput
    private var router: MIDIControllerRouter?
    private weak var attachedEngine: AudioEngine?
    private weak var attachedStore: SettingsStore?
    private(set) var computerKeyboard: ComputerKeyboardController?
    private var settingsSubscription: AnyCancellable?
    private var configuration: SettingsProfile?
    private var activeSource: MIDIInputSource?
    private var lastStatusTime: TimeInterval = 0
    init() {
        input = CoreMIDIInput()
        input.onSourcesChanged = { [weak self] in self?.refreshSources() }
        input.onMessages = { [weak self] messages, overflow in self?.receive(messages, overflow: overflow) }
        refreshSources()
    }
    func attach(engine: AudioEngine, store: SettingsStore) {
        guard attachedEngine !== engine || attachedStore !== store else { return }
        computerKeyboard?.releaseAll();router?.panic()
        attachedEngine=engine;attachedStore=store
        let nextRouter=MIDIControllerRouter(engine:engine,store:store)
        router=nextRouter
        computerKeyboard=ComputerKeyboardController(router:nextRouter,store:store)
        learningAddress=nil
        rackLearn.cancel()
        router?.onChange = { [weak self] in
            guard let self else { return }
            self.learningAddress = self.router?.learningAddress
            if self.learningAddress == nil, self.rackLearn.selected != nil { self.rackLearn.cancel() }
        }
        router?.onLearned = { [weak self] address, channel, cc in
            self?.rackLearn.completed(address: address, channel: channel, controller: cc)
        }
        rackLearn.onCancel = { [weak self] in self?.router?.cancelLearn() }
        rackLearn.onSelect = { [weak self, weak store] id, mode in
            guard let self, let store, store.profile.midi.enabled,
                  self.connectedSourceName != nil, let address = id.controlAddress else { return false }
            if store.profile.midi.controlsFollowTarget, let unit = MIDIConfiguration.parameterUnit(address) {
                store.selectMIDITarget(unit)
            }
            self.router?.beginLearn(address: address, mode: mode)
            return self.router?.learningAddress == address
        }
        settingsSubscription = store.$profile.filter(\.isValid).sink { [weak self] profile in
            self?.configuration = profile; self?.selectSource()
        }
    }
    func beginLearn(address: UInt32, mode: MIDIEncoderMode) { rackLearn.cancel(); router?.beginLearn(address: address, mode: mode) }
    func cancelLearn() { router?.cancelLearn() }
    func panic() { router?.panic() }
    func refreshSources() { sources = input.sources(); selectSource() }
    private func selectSource() {
        guard let profile = configuration else { error = input.error; return }
        let selected: MIDIInputSource?
        if !profile.midi.enabled { selected = nil }
        else if let id = profile.midi.sourceID { selected = sources.first { $0.id == id } }
        else { selected = sources.first { $0.name.localizedCaseInsensitiveContains("MiniLab") } ?? sources.first }
        if selected != activeSource {
            router?.cancelLearn(); router?.panic(); input.connect(selected)
            activeSource = selected?.endpoint == input.connectedEndpoint ? selected : nil
            connectedSourceName = activeSource?.name
        }
        error = input.error
    }
    func receive(_ messages: [MIDIMessage], overflow: Bool) {
        defer { router?.flushImmediate() }
        if overflow { router?.panic(); error = "MIDI-Eingang überlastet: Live-Noten beendet."; return }
        for message in messages { router?.receive(message) }
        let now = Date.timeIntervalSinceReferenceDate
        if let message = messages.last, now - lastStatusTime >= 0.05 {
            lastStatusTime = now
            switch message {
            case let .noteOn(c, n, v): lastMessage = "Kanal \(c) · Note \(n) · Velocity \(v)"
            case let .noteOff(c, n): lastMessage = "Kanal \(c) · Note \(n) aus"
            case let .controlChange(c, cc, v): lastMessage = "Kanal \(c) · CC \(cc) · Wert \(v)"
            }
        }
    }
}
