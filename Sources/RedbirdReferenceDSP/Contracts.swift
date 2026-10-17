import Foundation

public enum DSPEventKind: UInt8 { case parameter, noteOn, noteOff, drum, allNotesOff, pitchBend, step }
/// Host converts its AU/MIDI timestamps to blockrelative sample offsets. Scalar-only payload.
public struct DSPEvent {
    public var sampleOffset: UInt32
    public var kind: DSPEventKind
    public var unit: UInt8
    public var parameter: UInt64
    public var value: Float
    public var note: UInt8
    public var duration: UInt32
    public var flags: UInt8
    public init(sampleOffset: UInt32 = 0, kind: DSPEventKind, unit: UInt8 = 0, parameter: UInt64 = 0, value: Float = 0,
                note: UInt8 = 0, duration: UInt32 = 0, flags: UInt8 = 0) {
        self.sampleOffset = sampleOffset; self.kind = kind; self.unit = unit; self.parameter = parameter
        self.value = value; self.note = note; self.duration = duration; self.flags = flags
    }
}
public struct SampleView {
    public let pointer: UnsafePointer<Float>
    public let count: Int
    public let sampleRate: Double
    public init(pointer: UnsafePointer<Float>, count: Int, sampleRate: Double) {
        self.pointer = pointer; self.count = count; self.sampleRate = sampleRate
    }
}
/// A fixed table retains the actual owner of borrowed PCM for the entire engine lifetime.
public final class SampleBank {
    private let owner: AnyObject
    private let table: UnsafeMutablePointer<SampleView>
    public init(samples: [SampleView], owner: AnyObject) throws {
        guard samples.count == 46, samples.allSatisfy({ $0.count > 0 && $0.sampleRate.isFinite && $0.sampleRate > 0 }) else { throw DSPError.invalidSamples }
        self.owner = owner; table = .allocate(capacity: 46)
        for i in 0..<46 { table.advanced(by: i).initialize(to: samples[i]) }
    }
    deinit { table.deinitialize(count: 46); table.deallocate() }
    @inline(__always) public func sample(id: Int) -> SampleView? {
        guard (1000...1045).contains(id) else { return nil }
        return table[id - 1000]
    }
}
public enum DSPError: Error { case invalidSamples, invalidConfiguration, invalidState }
public struct EngineState: Codable {
    public var schemaVersion: Int
    public var parameters: [UInt64: Float]
    public init(schemaVersion: Int = 1, parameters: [UInt64: Float]) { self.schemaVersion = schemaVersion; self.parameters = parameters }
    public func validate() throws {
        guard schemaVersion == 1 else { throw DSPError.invalidState }
        let pcfRoutes: [DSPParameter] = [.s1PcfOn, .s2PcfOn, .d8PcfOn, .d9PcfOn]
        let compRoutes: [DSPParameter] = [.s1CompOn, .s2CompOn, .d8CompOn, .d9CompOn, .fxMasterCompOn]
        guard pcfRoutes.filter({ (parameters[$0.rawValue] ?? 0) > 0.5 }).count <= 1,
              compRoutes.filter({ (parameters[$0.rawValue] ?? 0) > 0.5 }).count <= 1 else { throw DSPError.invalidState }
        for (address,value) in parameters {
            guard let id = DSPParameter(rawValue: address), let v = id.validated(value), v == value else { throw DSPError.invalidState }
        }
    }
}
struct SmoothedValue {
    var current: Float = 0, target: Float = 0
    private var preciseCurrent: Double = 0, increment: Double = 0
    var remaining: UInt32 = 0
    mutating func set(_ value: Float, frames: UInt32) {
        target = value; remaining = frames
        if frames == 0 { current = value; preciseCurrent = Double(value); increment = 0 }
        else { increment = (Double(value) - preciseCurrent) / Double(frames) }
    }
    @inline(__always) mutating func advance() {
        if remaining > 0 {
            remaining -= 1
            preciseCurrent = remaining == 0 ? Double(target) : preciseCurrent + increment
            current = Float(preciseCurrent)
        }
    }
}
