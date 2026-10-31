import Foundation

public struct AutomationHostSnapshot: Sendable {
    public var document: SongAutomationDocument
    public var armedMask: UInt8
    public var pendingMask: UInt8
    public var status: AutomationRuntimeStatus?
    public var canUndo: Bool
    public var canRedo: Bool
    public var problem: String?
}

/// The sole host consumer of a runtime's capture queue. UI polling and AU state saves share this
/// instance. The lock serializes host calls only; the audio thread never enters this object.
public final class AutomationHostSession: @unchecked Sendable {
    private struct Take {
        var id: UInt64
        var lanes: [UInt32: SongAutomationLane] = [:]
        var endBeat: Double?
    }
    private let lock = NSLock()
    private var runtime: AutomationRuntime
    private var document = SongAutomationDocument()
    private var generation: UInt64 = 0
    private var revision: UInt64 = 0
    private var requestedConfigurationRevision: UInt64 = 0
    private var committedTakeIDs = Array(repeating: UInt64(0), count: 5)
    private var takes: [Int: Take] = [:]
    private var capturedPointCount = 0
    private var capacityStoppedTakes: [Int: UInt64] = [:]
    private var awaitingAdoption: [Int: UInt64] = [:]
    private var armedMask: UInt8 = 0
    private var status: AutomationRuntimeStatus?
    private var undoHistory: [SongAutomationDocument] = []
    private var redoHistory: [SongAutomationDocument] = []
    private var problem: String?
    private var overflowCount: UInt64 = 0

    public init(runtime: AutomationRuntime) {
        self.runtime = runtime
        do { try resetLocked(to: SongAutomationDocument(), runtime: runtime, clearHistory: true) }
        catch { problem = error.localizedDescription }
    }

    public func load(_ document: SongAutomationDocument?) throws {
        let value = document ?? SongAutomationDocument()
        try value.validate()
        try locked { try resetLocked(to: value, runtime: runtime, clearHistory: true) }
    }

    public func replaceRuntime(_ runtime: AutomationRuntime) throws {
        try locked {
            synchronizeLocked()
            var value = document
            var completedOwnerUndos: [SongAutomationDocument] = []
            for owner in AutomationOwner.allCases {
                guard let take = takes[owner.rawValue], !take.lanes.isEmpty else { continue }
                let next = try provisionalOwnerLocked(owner, take: take, document: value)
                if next != value { completedOwnerUndos.append(value) }
                value = next
            }
            try resetLocked(to: value, runtime: runtime, clearHistory: false)
            for previous in completedOwnerUndos { appendBounded(previous, to: &undoHistory) }
            if !completedOwnerUndos.isEmpty { redoHistory = [] }
        }
    }

    public func synchronize() -> AutomationHostSnapshot {
        locked { synchronizeLocked(); return snapshotLocked() }
    }

    public func snapshotForSaving() throws -> SongAutomationDocument? {
        try locked {
            synchronizeLocked()
            let value = try provisionalLocked()
            return value.tracks.contains(where: { $0.enabled || !$0.lanes.isEmpty }) ? value : nil
        }
    }

    public func setEnabled(owner: AutomationOwner, enabled: Bool) throws {
        try locked {
            synchronizeLocked()
            guard document.tracks[owner.rawValue].enabled != enabled else { return }
            var value = document
            value.tracks[owner.rawValue].enabled = enabled
            try changeDocumentLocked(value, recordUndo: true)
        }
    }

    public func setArmed(owner: AutomationOwner, armed: Bool) throws {
        try locked {
            synchronizeLocked()
            let bit = UInt8(1 << owner.rawValue)
            if armed && pendingMaskLocked() & bit != 0 { throw invalid("Diese Aufnahme wartet noch auf die Audio-Bestätigung.") }
            var value = document
            if armed { value.tracks[owner.rawValue].enabled = true }
            let nextMask = armed ? armedMask | bit : armedMask & ~bit
            guard value != document || nextMask != armedMask else { return }
            let oldMask = armedMask
            armedMask = nextMask
            do { try changeDocumentLocked(value, recordUndo: value != document) }
            catch { armedMask = oldMask; throw error }
        }
    }

    public func clear(owner: AutomationOwner) throws {
        try locked {
            synchronizeLocked()
            guard !busyLocked(owner: owner.rawValue) else { throw invalid("Aufnahme vor dem Löschen beenden.") }
            guard !document.tracks[owner.rawValue].lanes.isEmpty else { return }
            var value = document
            value.tracks[owner.rawValue].lanes = []
            try changeDocumentLocked(value, recordUndo: true)
        }
    }

    public func disarmAll() throws {
        try locked {
            synchronizeLocked()
            armedMask = 0
            try configureLocked(document)
        }
    }

    public func undo() throws {
        try locked {
            synchronizeLocked()
            guard !busyLocked() else { throw invalid("Undo ist während einer Aufnahme nicht verfügbar.") }
            guard let value = undoHistory.last else { return }
            let old = document
            try changeDocumentLocked(value, recordUndo: false)
            undoHistory.removeLast()
            appendBounded(old, to: &redoHistory)
        }
    }

    public func redo() throws {
        try locked {
            synchronizeLocked()
            guard !busyLocked() else { throw invalid("Redo ist während einer Aufnahme nicht verfügbar.") }
            guard let value = redoHistory.last else { return }
            let old = document
            try changeDocumentLocked(value, recordUndo: false)
            redoHistory.removeLast()
            appendBounded(old, to: &undoHistory)
        }
    }

    private func locked<T>(_ operation: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try operation()
    }

    private func resetLocked(to value: SongAutomationDocument, runtime next: AutomationRuntime, clearHistory: Bool) throws {
        let nextGeneration = max(generation, next.readStatus()?.generation ?? 0) &+ 1
        let bank = try next.prepareBank(document: value, documentGeneration: nextGeneration, revision: 1, committedTakeIDs: Array(repeating: 0, count: 5))
        try next.configure(enabledMask: enabledMask(value), armedMask: 0, documentGeneration: nextGeneration)
        try next.publishBank(bank)
        runtime = next
        document = value
        generation = nextGeneration
        revision = 1
        requestedConfigurationRevision = next.configurationRevision
        committedTakeIDs = Array(repeating: 0, count: 5)
        takes = [:]
        capturedPointCount = 0
        capacityStoppedTakes = [:]
        awaitingAdoption = [:]
        armedMask = 0
        status = nil
        problem = nil
        overflowCount = 0
        if clearHistory { undoHistory = []; redoHistory = [] }
        next.collectRetiredBanks()
    }

    private func synchronizeLocked() {
        guard let current = runtime.readStatus() else { runtime.collectRetiredBanks(); return }
        status = current.generation == generation ? current : nil
        if current.generation == generation {
            if current.appliedConfigurationRevision == requestedConfigurationRevision { armedMask = current.armedMask }
            for (owner, bankRevision) in awaitingAdoption where current.adoptedRevision >= bankRevision && current.pendingMask & UInt8(1 << owner) == 0 {
                awaitingAdoption.removeValue(forKey: owner)
            }
            if current.overflowCount > overflowCount { problem = "Automationsaufnahme übergelaufen; die bisherigen Punkte bleiben erhalten." }
            overflowCount = current.overflowCount
        }
        var buffer = Array(repeating: AutomationCaptureEvent(), count: 256)
        while true {
            let count = buffer.withUnsafeMutableBufferPointer { runtime.drainCapture(into: $0, through: current.completedBlockSequence) }
            for event in buffer.prefix(count) where event.generation == generation { consumeLocked(event) }
            if count < buffer.count { break }
        }
        runtime.collectRetiredBanks()
    }

    private func consumeLocked(_ event: AutomationCaptureEvent) {
        guard let owner = AutomationOwner(rawValue: Int(event.owner)) else { problem = "Ungültiger Aufnahmebereich."; return }
        let index = owner.rawValue
        switch event.kind {
        case .overflow:
            problem = "Automationsaufnahme übergelaufen; die bisherigen Punkte bleiben erhalten."
        case .begin:
            if takes[index] == nil { takes[index] = Take(id: event.takeID) }
        case .point:
            guard let parameter = ParameterID(rawValue: event.parameter), parameter.automationOwner == owner,
                  let address = parameter.automationAddress, parameter.automationValidated(event.value) == event.value,
                  parameter.automationValidated(event.baseValue) == event.baseValue,
                  event.beat.isFinite, (0...SongAutomationDocument.maxBeat).contains(event.beat) else {
                problem = "Ungültiger aufgenommener Automationspunkt."; return
            }
            guard takes[index]?.id == event.takeID else { problem = "Unvollständige Automationsaufnahme."; return }
            guard capacityStoppedTakes[index] != event.takeID else { return }
            let previousBeat = takes[index]?.lanes[address]?.points.last?.beat
            guard previousBeat.map({ $0 <= event.beat }) ?? true else { problem = "Automationspunkte liegen nicht in zeitlicher Reihenfolge."; return }
            let appending = previousBeat != event.beat
            let count = (takes[index]?.lanes[address]?.points.count ?? 0) + (appending ? 1 : 0)
            let firstBeat = takes[index]?.lanes[address]?.points.first?.beat ?? event.beat
            guard projectedPointCount(owner: index, address: address, firstBeat: firstBeat, lastBeat: event.beat, count: count) <= SongAutomationDocument.maximumPoints else {
                problem = "Automationskapazität erreicht; Aufnahme beendet und bisherige Punkte erhalten."
                capacityStoppedTakes[index] = event.takeID
                armedMask = 0
                do { try configureLocked(document) } catch { problem = error.localizedDescription }
                return
            }
            if takes[index]?.lanes[address] == nil { takes[index]!.lanes[address] = SongAutomationLane(address: address, baseValue: event.baseValue) }
            if appending {
                takes[index]!.lanes[address]!.points.append(SongAutomationPoint(beat: event.beat, value: event.value))
                capturedPointCount += 1
            } else { takes[index]!.lanes[address]!.points[count - 1].value = event.value }
        case .end:
            guard var take = takes[index], take.id == event.takeID else { return }
            take.endBeat = event.beat
            takes[index] = take
            do {
                let value = try document.replacing(owner: owner, captured: sortedLanes(take), endBeat: event.beat)
                var acknowledgements = committedTakeIDs
                acknowledgements[index] = event.takeID
                let nextRevision = revision &+ 1
                let bank = try runtime.prepareBank(document: value, documentGeneration: generation, revision: nextRevision, committedTakeIDs: acknowledgements)
                try runtime.publishBank(bank)
                if value != document { appendBounded(document, to: &undoHistory); redoHistory = [] }
                document = value
                committedTakeIDs = acknowledgements
                revision = nextRevision
                awaitingAdoption[index] = nextRevision
                capturedPointCount -= take.lanes.values.reduce(0) { $0 + $1.points.count }
                takes.removeValue(forKey: index)
                capacityStoppedTakes.removeValue(forKey: index)
            } catch { problem = error.localizedDescription }
        }
    }

    private func provisionalLocked() throws -> SongAutomationDocument {
        var value = document
        for owner in AutomationOwner.allCases {
            guard let take = takes[owner.rawValue], !take.lanes.isEmpty else { continue }
            value = try provisionalOwnerLocked(owner, take: take, document: value)
        }
        return value
    }

    private func provisionalOwnerLocked(_ owner: AutomationOwner, take: Take, document: SongAutomationDocument) throws -> SongAutomationDocument {
        let lastBeat = take.lanes.values.compactMap { $0.points.last?.beat }.max() ?? 0
        let endBeat = take.endBeat ?? max(lastBeat, status?.beat ?? lastBeat)
        return try document.replacing(owner: owner, captured: sortedLanes(take), endBeat: endBeat)
    }

    private func sortedLanes(_ take: Take) -> [SongAutomationLane] { take.lanes.values.sorted { $0.address < $1.address } }
    /// Count final storage without repeatedly merging long takes. Reserve a restoration point when
    /// an existing lane has later material, since the eventual exclusive end can lie between points.
    private func projectedPointCount(owner: Int, address: UInt32, firstBeat: Double, lastBeat: Double, count: Int) -> Int {
        var total = document.totalPointCount
        for index in 0..<5 {
            guard let take = takes[index] else { continue }
            for lane in take.lanes.values {
                if index == owner && lane.address == address { continue }
                guard let first = lane.points.first, let last = lane.points.last else { continue }
                total += projectedLaneDelta(owner: index, address: lane.address, firstBeat: first.beat, lastBeat: last.beat, count: lane.points.count)
            }
        }
        return total + projectedLaneDelta(owner: owner, address: address, firstBeat: firstBeat, lastBeat: lastBeat, count: count)
    }
    private func projectedLaneDelta(owner: Int, address: UInt32, firstBeat: Double, lastBeat: Double, count: Int) -> Int {
        guard let old = document.tracks[owner].lanes.first(where: { $0.address == address }) else { return count }
        let start = lowerBound(old.points, beat: firstBeat, inclusive: true)
        let end = lowerBound(old.points, beat: lastBeat, inclusive: false)
        return count - (end - start) + (end < old.points.count ? 1 : 0)
    }
    private func lowerBound(_ points: [SongAutomationPoint], beat: Double, inclusive: Bool) -> Int {
        var lower = 0, upper = points.count
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if inclusive ? points[middle].beat < beat : points[middle].beat <= beat { lower = middle + 1 }
            else { upper = middle }
        }
        return lower
    }
    private func enabledMask(_ value: SongAutomationDocument) -> UInt8 {
        value.tracks.enumerated().reduce(UInt8(0)) { $1.element.enabled ? $0 | UInt8(1 << $1.offset) : $0 }
    }
    private func configureLocked(_ value: SongAutomationDocument) throws {
        try runtime.configure(enabledMask: enabledMask(value), armedMask: armedMask, documentGeneration: generation)
        requestedConfigurationRevision = runtime.configurationRevision
    }
    private func changeDocumentLocked(_ value: SongAutomationDocument, recordUndo: Bool) throws {
        let nextRevision = revision &+ 1
        let bank = try runtime.prepareBank(document: value, documentGeneration: generation, revision: nextRevision, committedTakeIDs: committedTakeIDs)
        try configureLocked(value)
        try runtime.publishBank(bank)
        if recordUndo { appendBounded(document, to: &undoHistory); redoHistory = [] }
        document = value
        revision = nextRevision
    }
    private func appendBounded(_ value: SongAutomationDocument, to history: inout [SongAutomationDocument]) {
        history.append(value)
        if history.count > 128 { history.removeFirst(history.count - 128) }
    }
    private func pendingMaskLocked() -> UInt8 {
        awaitingAdoption.keys.reduce(status?.pendingMask ?? 0) { $0 | UInt8(1 << $1) }
    }
    private func busyLocked(owner: Int? = nil) -> Bool {
        let mask = pendingMaskLocked() | (status?.activeMask ?? 0)
        if let owner { return mask & UInt8(1 << owner) != 0 || takes[owner] != nil }
        return mask != 0 || !takes.isEmpty
    }
    private func snapshotLocked() -> AutomationHostSnapshot {
        AutomationHostSnapshot(document: document, armedMask: armedMask, pendingMask: pendingMaskLocked(), status: status,
                               canUndo: !busyLocked() && !undoHistory.isEmpty, canRedo: !busyLocked() && !redoHistory.isEmpty, problem: problem)
    }
    private func invalid(_ reason: String) -> RackDocumentError { .invalid(reason) }
}
