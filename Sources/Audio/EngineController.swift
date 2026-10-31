import Foundation
import RedbirdCore

/// One producer, on MainActor. Backpressure is handled here, never by render.
@MainActor public final class EngineController {
    public let mailbox: EngineMailbox
    var rackSink: ((inout RackPatternSnapshot) -> Bool)?
    var songSink: ((SongArrangement?) -> Bool)?
    private var songRevision: UInt64 = 0
    var mixerSink: ((MixerConfiguration?) -> Bool)?
    private var pendingMixer: (command:RenderCommand,configuration:MixerConfiguration?)?
    var parameterSink: ((ParameterID, Float) -> Void)?
    var onLiveOverflow: (() -> Void)?
    public var parameterLimits: [ParameterID: NormalizedControlRange] = [:]
    private struct PendingParameter { var value: Float; var source: ParameterChangeSource }
    private var pendingParameters: [ParameterID: PendingParameter] = [:]
    private var parameterSource: ParameterChangeSource = .manual

    @discardableResult func withParameterSource<T>(_ source: ParameterChangeSource, _ changes: () throws -> T) rethrows -> T {
        let previous = parameterSource
        parameterSource = source
        defer { parameterSource = previous }
        return try changes()
    }
    private var pendingTransport: [RenderCommand] = []
    private var pendingSoloMask: UInt32?
    private var hasPendingRack = false
    private var patternLaunchBatchDepth = 0
    private var rack = RackPatternSnapshot()
    private var revision: UInt64 = 0
    public init(mailbox: EngineMailbox) { self.mailbox = mailbox }

    @discardableResult public func setParameter(_ id: ParameterID, value: Float) -> UInt64? {
        guard parameterSource != .playback else { return 0 }
        guard var value = id.validated(value) else { return nil }
        if let range = parameterLimits[id] { value = range.clamp(value) }
        guard flushMixer() else { pendingParameters[id] = PendingParameter(value: value, source: parameterSource);return nil }
        if let parameterSink { parameterSink(id, value); return 0 }
        if !pendingParameters.isEmpty { pendingParameters[id] = PendingParameter(value: value, source: parameterSource); return nil }
        let next = revision &+ 1
        let command = RenderCommand(kind: 1, parameter: id.rawValue, value: value, revision: next, source: parameterSource)
        guard mailbox.trySubmit(command) else { pendingParameters[id] = PendingParameter(value: value, source: parameterSource); return nil }
        revision = next; return next
    }
    public func publishRack(_ value: RackPatternSnapshot) {
        rack = value
        songRevision &+= 1; rack.storage.song.revision = songRevision
        publishCurrentRack()
    }
    /// Apply a multi-unit selection as one coherent audio snapshot.
    public func withPatternLaunchBatch(_ changes: () -> Void) {
        patternLaunchBatchDepth += 1
        defer {
            patternLaunchBatchDepth -= 1
            if patternLaunchBatchDepth == 0 && hasPendingRack { publishCurrentRack() }
        }
        changes()
    }
    private func publishCurrentRack() {
        guard patternLaunchBatchDepth == 0 else { hasPendingRack = true; return }
        let next = revision &+ 1
        rack.revision = next
        if rackSink?(&rack) ?? (mailbox.publishPatternSnapshot(&rack) != nil) { revision = next; hasPendingRack = false }
        else { hasPendingRack = true }
    }
    public func publishSongArrangement(_ arrangement: SongArrangement?) {
        guard arrangement?.isValid != false else { return }
        rack.setSongArrangement(arrangement)
        songRevision &+= 1; rack.storage.song.revision = songRevision
        _ = songSink?(arrangement)
        publishCurrentRack()
    }
    public func seekSong(to beat: Double) {
        guard beat.isFinite, (0...65536).contains(beat) else { return }
        submitTransport(.init(kind: 13, integer: beat.bitPattern, generation: mailbox.transportGeneration))
    }
    public func publishPCF(_ configuration: PCFConfiguration) {
        guard parameterSource != .playback, configuration.isValid else { return }
        rack.setPCF(configuration); publishCurrentRack()
    }
    public func publishEditedPatterns(unit: UnitID, id: PatternID, patterns: [(PatternID,FixedPattern)], synthPatterns: [(PatternID,FixedSynthPattern)] = []) {
        for (id,pattern) in patterns { rack.setPattern(pattern,unit:unit,id:id) }
        for (id,pattern) in synthPatterns { rack.setSynthPattern(pattern,unit:unit,id:id) }
        rack.select(unit:unit,id:id);publishCurrentRack()
    }
    public func updatePattern(unit: UnitID, id: PatternID, revision: UInt64, pattern: FixedPattern? = nil) {
        if let pattern { rack.setPattern(pattern, unit: unit, id: id) }
        rack.setRevision(revision, unit: unit, id: id)
        publishCurrentRack()
    }
    /// Publish the requested selection; render commits it at this unit's pattern end.
    public func requestPatternLaunch(unit: UnitID, id: PatternID) {
        rack.select(unit: unit, id: id); publishCurrentRack()
    }
    /// Monitor-only command; deliberately bypasses the AU parameter tree and song storage.
    public func setSoloMask(_ mask: UInt32) {
        let mask = mask & 15
        if mailbox.trySubmit(RenderCommand(kind: 11, integer: UInt64(mask))) {
            pendingSoloMask = nil
        } else { pendingSoloMask = mask }
    }

    public func setRecordingArmed(_ armed: Bool) {
        submitTransport(RenderCommand(kind: 10, value: armed ? 1 : 0, generation: mailbox.transportGeneration))
    }
    public func start() {
        let command = RenderCommand.play(generation: mailbox.transportGeneration)
        submitTransport(command)
    }
    public func setMixerConfiguration(_ configuration:MixerConfiguration?) {
        guard parameterSource != .playback, configuration?.isValid != false else { return }
        pendingMixer=(RenderCommand.mixerConfiguration(configuration, source: parameterSource),configuration)
        _=flushMixer()
    }
    @discardableResult private func flushMixer()->Bool {
        guard let pendingMixer else { return true }
        let accepted=mixerSink?(pendingMixer.configuration) ?? mailbox.trySubmit(pendingMixer.command)
        if accepted { self.pendingMixer=nil }
        return accepted
    }
    private func submitTransport(_ command: RenderCommand) {
        // Only the UI owns this retry list; discrete operations preserve FIFO order.
        if !flushMixer() || !pendingTransport.isEmpty || !mailbox.trySubmit(command) { pendingTransport.append(command) }
    }
    public func stop() {
        pendingTransport.removeAll(keepingCapacity: true)
        mailbox.requestStop()
    }
    public func rewind() {
        let command = RenderCommand(kind: 3, generation: mailbox.transportGeneration)
        submitTransport(command)
    }
    @discardableResult public func preview(unit: UnitID, midiNote: Int, accent: Bool) -> Bool {
        guard unit == .tb303One || unit == .tb303Two, (0...127).contains(midiNote) else { return false }
        return mailbox.trySubmit(RenderCommand(kind: 4, unit: unit.rawValue, value: accent ? 1 : 0, integer: UInt64(midiNote), generation: mailbox.transportGeneration))
    }
    public func liveNoteOn(unit: Int, note: Int, velocity: Float) {
        guard (0..<4).contains(unit), (0...127).contains(note), velocity.isFinite, velocity > 0 else { return }
        submitLive(RenderCommand(kind: 6, unit: UInt32(unit), value: min(1, velocity), integer: UInt64(note), generation: mailbox.transportGeneration))
    }
    public func liveNoteOff(unit: Int, note: Int) {
        guard (0..<2).contains(unit), (0...127).contains(note) else { return }
        submitLive(RenderCommand(kind: 7, unit: UInt32(unit), integer: UInt64(note), generation: mailbox.transportGeneration))
    }
    public func livePanic() { submitLive(RenderCommand(kind: 8, generation: mailbox.transportGeneration)) }
    private func submitLive(_ command: RenderCommand) {
        // A stalled device must not leave an unbounded list of live notes.
        guard pendingTransport.count < 256 else {
            if let onLiveOverflow { onLiveOverflow() } else { stop() }
            return
        }
        submitTransport(command)
    }
    public func flushPending() {
        guard flushMixer() else { return }
        if let mask = pendingSoloMask { setSoloMask(mask) }
        // Fixed maximum number of distinct IDs; allocations here belong to UI only.
        for id in pendingParameters.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            guard let value = pendingParameters[id] else { continue }
            let next = revision &+ 1
            if !mailbox.trySubmit(RenderCommand(kind: 1, parameter: id.rawValue, value: value.value, revision: next, source: value.source)) { break }
            revision = next; pendingParameters.removeValue(forKey: id)
        }
        while let command = pendingTransport.first {
            guard command.generation != mailbox.transportGeneration || mailbox.trySubmit(command) else { break }
            pendingTransport.removeFirst()
        }
        if hasPendingRack { publishCurrentRack() }
    }
}
