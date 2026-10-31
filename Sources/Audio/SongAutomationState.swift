import Combine
import RedbirdCore

/// Main-thread presentation of audio-clocked capture. The engine's existing UI poll calls synchronize().
@MainActor final class SongAutomationState: ObservableObject {
    let session: AutomationHostSession
    private(set) var document = SongAutomationDocument()
    private(set) var status: AutomationRuntimeStatus?

    struct Area: Equatable, Identifiable {
        let owner: AutomationOwner
        let enabled: Bool
        let laneCount: Int
        let pointCount: Int
        var id: Int { owner.rawValue }
    }

    @Published private(set) var areas: [Area] = []
    @Published private(set) var armedMask: UInt8 = 0
    @Published private(set) var activeMask: UInt8 = 0
    @Published private(set) var pendingMask: UInt8 = 0
    @Published private(set) var playingSong = false
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    @Published private(set) var problem: String?
    @Published private(set) var overflowCount: UInt64 = 0
    private var actionProblem: String?

    init(session: AutomationHostSession) {
        self.session = session
        synchronize()
    }

    var editingBlocked: Bool { activeMask != 0 || pendingMask != 0 }
    func isArmed(_ owner: AutomationOwner) -> Bool { armedMask & bit(owner) != 0 }
    func isActive(_ owner: AutomationOwner) -> Bool { activeMask & bit(owner) != 0 }
    func isPending(_ owner: AutomationOwner) -> Bool { pendingMask & bit(owner) != 0 }

    @discardableResult func synchronize() -> AutomationHostSnapshot {
        let snapshot = session.synchronize()
        document = snapshot.document
        status = snapshot.status
        let nextAreas = AutomationOwner.allCases.map { owner in
            let track = snapshot.document.tracks[owner.rawValue]
            return Area(owner: owner, enabled: track.enabled, laneCount: track.lanes.count,
                        pointCount: track.lanes.reduce(0) { $0 + $1.points.count })
        }
        if areas != nextAreas { areas = nextAreas }
        if armedMask != snapshot.armedMask { armedMask = snapshot.armedMask }
        if pendingMask != snapshot.pendingMask { pendingMask = snapshot.pendingMask }
        let active = snapshot.status?.activeMask ?? 0
        if activeMask != active { activeMask = active }
        let playing = snapshot.status?.playingSong ?? false
        if playingSong != playing { playingSong = playing }
        if canUndo != snapshot.canUndo { canUndo = snapshot.canUndo }
        if canRedo != snapshot.canRedo { canRedo = snapshot.canRedo }
        let overflow = snapshot.status?.overflowCount ?? 0
        if overflowCount != overflow { overflowCount = overflow }
        let nextProblem = actionProblem ?? snapshot.problem
        if problem != nextProblem { problem = nextProblem }
        return snapshot
    }

    func setEnabled(owner: AutomationOwner, enabled: Bool) {
        perform { try session.setEnabled(owner: owner, enabled: enabled) }
    }
    func setArmed(owner: AutomationOwner, armed: Bool) {
        perform { try session.setArmed(owner: owner, armed: armed) }
    }
    func clear(owner: AutomationOwner) { perform { try session.clear(owner: owner) } }
    func undo() { perform { try session.undo() } }
    func redo() { perform { try session.redo() } }
    func dismissProblem() { actionProblem = nil; synchronize() }

    private func perform(_ action: () throws -> Void) {
        do { try action(); actionProblem = nil }
        catch { actionProblem = error.localizedDescription }
        synchronize()
    }
    private func bit(_ owner: AutomationOwner) -> UInt8 { UInt8(1) << owner.rawValue }
}
