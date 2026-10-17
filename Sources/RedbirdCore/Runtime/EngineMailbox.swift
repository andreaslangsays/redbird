import RealtimeSupport
/// SPSC: host methods have one MainActor producer; render has one consumer.
public final class EngineMailbox {
    public let handle: OpaquePointer
    public init() {
        guard let p = rt_mailbox_create() else { preconditionFailure("Could not allocate engine mailbox") }
        handle = p
    }
    deinit { rt_mailbox_destroy(handle) }
    public var isLockFree: Bool { rt_mailbox_lock_free(handle) }
    public var transportGeneration: UInt64 { rt_generation(handle) }
    public var queueDepth: UInt64 { rt_queue_depth(handle) }
    @discardableResult public func requestStop() -> UInt64 { rt_request_stop(handle) }
    public func trySubmit(_ command: RenderCommand) -> Bool { rt_submit(handle, command.storage) }
    public func pop() -> RenderCommand? {
        var command = RTCommand()
        guard rt_pop(handle, &command) else { return nil }
        var result = RenderCommand(kind: 0); result.storage = command; return result
    }
    /// HOST-only value convenience. Small-stack producers should use the inout
    /// overload with caller-owned heap storage, or rt_publish_snapshot directly.
    public func publishPatternSnapshot(_ snapshot: RackPatternSnapshot) -> SnapshotToken? {
        let token = rt_publish_snapshot(handle, snapshot.storagePointer)
        return token == 0 ? nil : SnapshotToken(rawValue: token)
    }
    /// Avoids a whole-rack transfer temporary; the C mailbox copies into a FREE slot.
    public func publishPatternSnapshot(_ snapshot: inout RackPatternSnapshot) -> SnapshotToken? {
        let token = rt_publish_snapshot(handle, snapshot.storagePointer)
        return token == 0 ? nil : SnapshotToken(rawValue: token)
    }
    public func claimSnapshot() -> (pointer: UnsafePointer<RTRackSnapshot>, token: SnapshotToken)? {
        var token: UInt64 = 0
        guard let pointer = rt_claim_snapshot(handle, &token) else { return nil }
        return (pointer, SnapshotToken(rawValue: token))
    }
    public func releaseSnapshot(_ token: SnapshotToken) { rt_release_snapshot(handle, token.rawValue) }
}
