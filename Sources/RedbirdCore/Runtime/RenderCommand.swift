import RealtimeSupport
public struct RenderCommand {
    public var storage: RTCommand
    public var integer: UInt64 { storage.integer }
    public var generation: UInt64 { storage.generation }
    public init(kind: UInt32, parameter: UInt32 = 0, unit: UInt32 = 0, value: Float = 0, integer: UInt64 = 0, generation: UInt64 = 0, revision: UInt64 = 0) {
        storage = RTCommand(); storage.kind = kind; storage.parameter = parameter; storage.unit = unit
        storage.value = value; storage.integer = integer; storage.generation = generation; storage.revision = revision
    }
    public static func play(generation: UInt64) -> Self { Self(kind: 2, generation: generation) }
    public static func testValue(_ value: UInt64) -> Self { Self(kind: 0, integer: value) }
}
