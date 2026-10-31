import Foundation
import RedbirdNativeEngine

public enum AutomationCaptureKind: UInt8, Sendable { case begin = 0, point = 1, end = 2, overflow = 3 }
public enum AutomationCaptureEndReason: UInt8, Sendable { case disarm = 0, stop = 1, songEnd = 2, overflow = 3, discontinuity = 4 }
public struct AutomationCaptureEvent: Sendable {
    public var sequence, generation, takeID, blockSequence: UInt64
    public var beat: Double
    public var value, baseValue: Float
    public var parameter: UInt32
    public var kind: AutomationCaptureKind
    public var owner: UInt8
    public var reason: AutomationCaptureEndReason
    public init(sequence: UInt64 = 0, generation: UInt64 = 0, takeID: UInt64 = 0, blockSequence: UInt64 = 0, beat: Double = 0, value: Float = 0, baseValue: Float = 0, parameter: UInt32 = 0, kind: AutomationCaptureKind = .point, owner: UInt8 = 0, reason: AutomationCaptureEndReason = .disarm) {
        self.sequence=sequence;self.generation=generation;self.takeID=takeID;self.blockSequence=blockSequence;self.beat=beat;self.value=value;self.baseValue=baseValue;self.parameter=parameter;self.kind=kind;self.owner=owner;self.reason=reason
    }
    init(_ e: RedbirdAutomationEvent) { self.init(sequence:e.sequence,generation:e.generation,takeID:e.takeID,blockSequence:e.blockSequence,beat:e.beat,value:e.value,baseValue:e.baseValue,parameter:e.parameter,kind:AutomationCaptureKind(rawValue:e.kind)!,owner:e.owner,reason:AutomationCaptureEndReason(rawValue:e.reason)!) }
}
public struct AutomationRuntimeStatus: Sendable {
    public var generation, adoptedRevision, completedBlockSequence, appliedConfigurationRevision: UInt64
    public var beat: Double
    public var playingSong: Bool
    public var armedMask, activeMask, pendingMask: UInt8
    public var overflowCount: UInt64
    public var currentValues: [Float]
    public var latchedParameterBits: [UInt64]
    public init(generation: UInt64 = 0, adoptedRevision: UInt64 = 0, completedBlockSequence: UInt64 = 0, appliedConfigurationRevision: UInt64 = 0, beat: Double = 0, playingSong: Bool = false, armedMask: UInt8 = 0, activeMask: UInt8 = 0, pendingMask: UInt8 = 0, overflowCount: UInt64 = 0, currentValues: [Float] = Array(repeating:0,count:256), latchedParameterBits: [UInt64] = Array(repeating:0,count:4)) { self.generation=generation;self.adoptedRevision=adoptedRevision;self.completedBlockSequence=completedBlockSequence;self.appliedConfigurationRevision=appliedConfigurationRevision;self.beat=beat;self.playingSong=playingSong;self.armedMask=armedMask;self.activeMask=activeMask;self.pendingMask=pendingMask;self.overflowCount=overflowCount;self.currentValues=currentValues;self.latchedParameterBits=latchedParameterBits }
}
public final class PreparedAutomationBank {
    fileprivate var handle: OpaquePointer?
    fileprivate init(_ handle: OpaquePointer) { self.handle=handle }
    deinit { if let handle { redbird_automation_bank_destroy(handle) } }
}
public final class AutomationRuntime {
    let handle: OpaquePointer
    private let parameters: UnsafeMutablePointer<UInt32>
    private let values: UnsafeMutablePointer<Float>
    public init() { handle=redbird_automation_create()!;parameters = .allocate(capacity:256);values = .allocate(capacity:256) }
    deinit { redbird_automation_destroy(handle);parameters.deallocate();values.deallocate() }
    public func prepareBank(document: SongAutomationDocument, documentGeneration: UInt64, revision: UInt64, committedTakeIDs: [UInt64]) throws -> PreparedAutomationBank {
        try document.validate()
        guard committedTakeIDs.count==5 else { throw RackDocumentError.invalid("Automation acknowledgements require five owners") }
        let bank = committedTakeIDs.withUnsafeBufferPointer { redbird_automation_bank_create(documentGeneration,revision,$0.baseAddress)! }
        let prepared=PreparedAutomationBank(bank)
        for (owner,track) in document.tracks.enumerated() { for lane in track.lanes {
            guard let id=ParameterID.automationParameter(address:lane.address) else { throw RackDocumentError.invalid("Unknown automation control") }
            let beats=lane.points.map(\.beat), values=lane.points.map(\.value)
            let valid=beats.withUnsafeBufferPointer { b in values.withUnsafeBufferPointer { v in redbird_automation_bank_lane(bank,id.rawValue,UInt8(owner),lane.baseValue,b.baseAddress,v.baseAddress,UInt32(b.count)) } }
            guard valid else { throw RackDocumentError.invalid("Automation capacity exceeded") }
        } }
        return prepared
    }
    public func publishBank(_ bank: PreparedAutomationBank) throws { guard let h=bank.handle,redbird_automation_publish(handle,h) else { throw RackDocumentError.invalid("Stale automation bank") };bank.handle=nil }
    public func configure(enabledMask: UInt8, armedMask: UInt8, documentGeneration: UInt64) throws { guard enabledMask<32,armedMask<32 else { throw RackDocumentError.invalid("Invalid automation owner mask") };redbird_automation_configure(handle,enabledMask,armedMask,documentGeneration) }
    public func drainCapture(into buffer: UnsafeMutableBufferPointer<AutomationCaptureEvent>, through: UInt64) -> Int {
        // HOST only. Small stack-sized chunks avoid coupling Swift layout to the C ABI.
        var event=RedbirdAutomationEvent();var n=0
        while n<buffer.count && redbird_automation_drain(handle,&event,1,through)>0 { buffer[n]=AutomationCaptureEvent(event);n+=1 }
        return n
    }
    public func readStatus() -> AutomationRuntimeStatus? {
        var s=RedbirdAutomationStatus();guard redbird_automation_status(handle,&s) else{return nil}
        let current=withUnsafeBytes(of:s.currentValues){Array($0.bindMemory(to:Float.self))},bits=withUnsafeBytes(of:s.latchedParameterBits){Array($0.bindMemory(to:UInt64.self))}
        return .init(generation:s.generation,adoptedRevision:s.adoptedRevision,completedBlockSequence:s.completedBlockSequence,appliedConfigurationRevision:s.appliedConfigurationRevision,beat:s.beat,playingSong:s.playingSong != 0,armedMask:s.armedMask,activeMask:s.activeMask,pendingMask:s.pendingMask,overflowCount:s.overflowCount,currentValues:current,latchedParameterBits:bits)
    }
    public var configurationRevision: UInt64 { redbird_automation_configuration_revision(handle) }
    public func collectRetiredBanks() { redbird_automation_collect(handle) }
    func begin(beat: Double, playing: Bool) { redbird_automation_begin_segment(handle,beat,playing) }
    func complete(beat: Double, playing: Bool) { redbird_automation_complete_segment(handle,beat,playing) }
    func finish(_ reason: AutomationCaptureEndReason) { redbird_automation_finish(handle,reason.rawValue) }
    func change(_ id: ParameterID, _ value: Float, source: ParameterChangeSource) {
        if source == .manual,let owner=id.automationOwner { redbird_automation_manual(handle,id.rawValue,UInt8(owner.rawValue),value) }
        else { redbird_automation_value(handle,id.rawValue,value) }
    }
    func applyDue(beat: Double, apply: (ParameterID,Float)->Void) { let count=redbird_automation_due(handle,beat,parameters,values);for i in 0..<Int(count) { if let id=ParameterID(rawValue:parameters[i]) { apply(id,values[i]) } } }
    func framesToNext(beat: Double, beatsPerSample: Double, maximum: Int) -> Int { let next=redbird_automation_next_beat(handle,beat);guard next.isFinite else{return maximum};return min(maximum,max(1,Int(ceil((next-beat)/beatsPerSample-0.000001)))) }
    var armedMask: UInt8 { redbird_automation_armed(handle) }
}
