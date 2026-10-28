import Foundation

public enum MixerEffect: Int, CaseIterable, Codable, Sendable {
    case distortion, pcf, compressor
    public var title:String { switch self { case .distortion:return "DIST";case .pcf:return "PCF";case .compressor:return "COMP" } }
}
public struct ChannelEffectMix: Codable, Equatable, Sendable {
    public var distortion:Float=1
    public var pcf:Float=1
    public var compressor:Float=1
    public init(distortion:Float=1,pcf:Float=1,compressor:Float=1) { self.distortion=distortion;self.pcf=pcf;self.compressor=compressor }
    public subscript(_ effect:MixerEffect)->Float {
        get { switch effect {case .distortion:return distortion;case .pcf:return pcf;case .compressor:return compressor} }
        set { switch effect {case .distortion:distortion=newValue;case .pcf:pcf=newValue;case .compressor:compressor=newValue} }
    }
    public var isValid:Bool { [distortion,pcf,compressor].allSatisfy { $0.isFinite && (0...1).contains($0) } }
}
/// Presence opts into independent channel effects; absence retains legacy playback.
public struct MixerConfiguration: Codable, Equatable, Sendable {
    public var channels:[ChannelEffectMix]
    public init(channels:[ChannelEffectMix]=Array(repeating:ChannelEffectMix(),count:4)) { self.channels=channels }
    public var isValid:Bool { channels.count==4 && channels.allSatisfy(\.isValid) }
    public func parameterValue(_ id:ParameterID)->Float? {
        if id == .mixerEnabled { return 1 }
        guard let location=id.mixerLocation,channels.indices.contains(location.unit) else { return nil }
        return channels[location.unit][location.effect]
    }
    public mutating func setParameter(_ id:ParameterID,value:Float) {
        guard let location=id.mixerLocation,channels.indices.contains(location.unit),value.isFinite,(0...1).contains(value) else { return }
        channels[location.unit][location.effect]=value
    }
}
extension ParameterID {
    public static let mixerMixIDs:[ParameterID]=[.s1DistMix,.s1PcfMix,.s1CompMix,.s2DistMix,.s2PcfMix,.s2CompMix,.d8DistMix,.d8PcfMix,.d8CompMix,.d9DistMix,.d9PcfMix,.d9CompMix]
    public var mixerLocation:(unit:Int,effect:MixerEffect)? {
        guard let index=Self.mixerMixIDs.firstIndex(of:self) else { return nil }
        return (index/3,MixerEffect(rawValue:index%3)!)
    }
    public static let compressorRouteIDs:[ParameterID]=[.s1CompOn,.s2CompOn,.d8CompOn,.d9CompOn,.fxMasterCompOn]
    public static func mixerMixID(unit:Int,effect:MixerEffect)->ParameterID { mixerMixIDs[unit*3+effect.rawValue] }
}
