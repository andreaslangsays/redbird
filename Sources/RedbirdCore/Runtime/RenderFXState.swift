internal struct RenderFXState {
    // MARK: - Master Section
    var masterVolume: Float = 0.8
    var masterCompOn: Bool = false
    
    // MARK: - PCF (Pattern Controlled Filter)
    var pcfOn: Bool = true
    var pcfPattern: Int = 5
    var pcfIsBP: Bool = false // false = LP, true = BP
    var pcfFreq: Float = 0.5
    var pcfQ: Float = 0.5
    var pcfAmt: Float = 0.5
    var pcfDec: Float = 0.5
    
    // MARK: - Delay
    var delayOn: Bool = true
    var delaySteps: Int = 3
    var delayIsTriplet: Bool = false
    var delayFeedback: Float = 0.45
    var delayPan: Float = 0.5
    
    // MARK: - Distortion
    var distOn: Bool = true
    var distAmount: Float = 0.3
    var distShape: Float = 0.5
    
    // MARK: - Compressor
    var compOn: Bool = true
    var compRatio: Float = 0.5
    var compThres: Float = 0.5
    
    init() {}
}

internal struct UnitRouting { var pcfOn = false; var compOn = false; var distOn = false; var isMixOn = true }
