import RedbirdCore
import Foundation
import Combine

/// Master and FX Rack State for Redbird
public final class MasterFXState: ObservableObject {
    // MARK: - Master Section
    @Published public var masterVolume: Float = 0.8
    @Published public var masterCompOn: Bool = false
    
    // MARK: - PCF (Pattern Controlled Filter)
    @Published public var pcfOn: Bool = true
    @Published public var pcfPattern: Int = 5
    @Published public var pcfIsBP: Bool = false // false = LP, true = BP
    @Published public var pcfFreq: Float = 0.5
    @Published public var pcfQ: Float = 0.5
    @Published public var pcfAmt: Float = 0.5
    @Published public var pcfDec: Float = 0.5
    
    @Published public var pcfConfiguration = PCFConfiguration() { didSet { if !pcfConfiguration.isValid { pcfConfiguration = oldValue } } }
    @Published public var pcfPlayhead: Float = 0

    // MARK: - Delay
    @Published public var delayOn: Bool = true
    @Published public var delaySteps: Int = 3
    @Published public var delayIsTriplet: Bool = false
    @Published public var delayFeedback: Float = 0.45
    @Published public var delayPan: Float = 0.5
    
    // MARK: - Distortion
    @Published public var distOn: Bool = true
    @Published public var distAmount: Float = 0.3
    @Published public var distShape: Float = 0.5
    
    // MARK: - Compressor
    @Published public var compOn: Bool = true
    @Published public var compRatio: Float = 0.5
    @Published public var compThres: Float = 0.5
    
    public init() {}
}
