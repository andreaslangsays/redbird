import Foundation

extension ParameterID {
    /// The owner is determined by the sound control, including controls without a legacy DSP ID.
    public var automationOwner: AutomationOwner? {
        if let location = mixerLocation { return AutomationOwner(rawValue: location.unit) }
        switch rawValue {
        case Self.s1Tune.rawValue...Self.s1CompOn.rawValue, Self.s1Engine.rawValue...Self.s1Motion.rawValue: return .synthOne
        case Self.s2Tune.rawValue...Self.s2CompOn.rawValue, Self.s2Engine.rawValue...Self.s2Motion.rawValue: return .synthTwo
        case Self.d8LtIsConga.rawValue...Self.d8CompOn.rawValue: return .tr808
        case Self.d9AccentLevel.rawValue...Self.d9CompOn.rawValue,
             Self.d9Engine.rawValue...Self.d9LinnChipRD.rawValue: return .tr909
        case Self.fxMasterVolume.rawValue...Self.fxCompThres.rawValue: return .fxMaster
        default: return Self.customPCFIDs.contains(self) || self == .mixerEnabled ? .fxMaster : nil
        }
    }

    public var automationAddress: UInt32? {
        automationOwner == nil ? nil : UInt32(audioUnitAddress)
    }

    private static let automationParametersByAddress: [UInt32: ParameterID] = Dictionary(
        uniqueKeysWithValues: allCases.compactMap { id in id.automationAddress.map { ($0, id) } }
    )

    public static func automationParameter(address: UInt32) -> ParameterID? {
        automationParametersByAddress[address]
    }

    /// Canonical applied value. Stored documents must already contain this canonical form.
    public func automationValidated(_ value: Float) -> Float? {
        guard automationOwner != nil, let result = validated(value) else { return nil }
        if nativeParameter?.isDiscrete == true && self != .fxDelaySteps && self != .fxPcfPattern {
            return result >= 0.5 ? 1 : 0
        }
        return result
    }
}
