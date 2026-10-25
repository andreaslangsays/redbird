import Foundation
import RealtimeSupport
import RedbirdReferenceDSP

public struct PCFConfiguration: Codable, Equatable {
    public enum Mode: String, Codable { case classic, custom }
    public var mode: Mode = .classic
    public var steps: [Float] = (0..<32).map { Float($0 % 8) / 7 }
    public var frequency: Float = 0.35
    public var resonance: Float = 0.65
    public var amount: Float = 0.5
    public var smoothing: Float = 0.1
    public var maximumOpening: Float = 0.85
    public var maximumResonance: Float = 0.7
    public var bandpass = false
    public init() {}
    public var isValid: Bool {
        [16,32,64].contains(steps.count) && steps.allSatisfy { $0.isFinite && (0...1).contains($0) }
        && [frequency,resonance,amount,smoothing,maximumOpening,maximumResonance].allSatisfy { $0.isFinite && (0...1).contains($0) }
    }
    public static func smoothingSeconds(_ value: Float) -> Double { 0.003 + 0.097 * Double(value) * Double(value) }
    public func opening(at step: Int) -> Float { guard !steps.isEmpty else { return 0 }; return min(maximumOpening, frequency + steps[max(0,min(steps.count-1,step))] * amount) }
    public mutating func resize(to count: Int) {
        guard [16,32,64].contains(count), !steps.isEmpty else { return }
        let previous = steps
        steps = (0..<count).map { previous[min(previous.count-1,$0*previous.count/count)] }
    }
    public mutating func paint(from start: Int, value startValue: Float, to end: Int, value endValue: Float) {
        guard isValid, startValue.isFinite, endValue.isFinite else { return }
        let a = max(0,min(steps.count-1,start)), b = max(0,min(steps.count-1,end))
        for i in min(a,b)...max(a,b) {
            let fraction = a == b ? Float(1) : Float(i-a)/Float(b-a)
            steps[i] = max(0,min(1,startValue+(endValue-startValue)*fraction))
        }
    }
    public mutating func importClassic(pattern: Int) {
        let p = max(0,min(54,pattern)), period = Int(OriginalPCFPatterns.periods[p]), grid = Int(OriginalPCFPatterns.grids[p])
        steps = steps.indices.map { i in min(1,Float(OriginalPCFPatterns.cell(pattern:p,step:(i*grid/steps.count)%period) & 0xfe)/120) }
    }
    public func parameterValue(_ id: ParameterID) -> Float {
        switch id {
        case .pcfMode: return mode == .custom ? 1 : 0
        case .customPcfFrequency: return frequency
        case .customPcfResonance: return resonance
        case .customPcfAmount: return amount
        case .customPcfSmoothing: return smoothing
        case .customPcfMaxOpening: return maximumOpening
        case .customPcfMaxResonance: return maximumResonance
        case .customPcfBandpass: return bandpass ? 1 : 0
        default: return 0
        }
    }
    public mutating func setParameter(_ id: ParameterID, value: Float) {
        guard let v = id.validated(value) else { return }
        switch id {
        case .pcfMode: mode = v > 0.5 ? .custom : .classic
        case .customPcfFrequency: frequency = v
        case .customPcfResonance: resonance = v
        case .customPcfAmount: amount = v
        case .customPcfSmoothing: smoothing = v
        case .customPcfMaxOpening: maximumOpening = v
        case .customPcfMaxResonance: maximumResonance = v
        case .customPcfBandpass: bandpass = v > 0.5
        default: break
        }
    }
    public func writeSteps(to rack: UnsafeMutablePointer<RTRackSnapshot>) {
        guard isValid else { return }
        steps.withUnsafeBufferPointer { rt_set_pcf_pattern(rack, $0.baseAddress, UInt32($0.count)) }
    }
}

extension RackPatternSnapshot {
    public mutating func setPCF(_ configuration: PCFConfiguration) {
        configuration.writeSteps(to: &storage)
    }
}
