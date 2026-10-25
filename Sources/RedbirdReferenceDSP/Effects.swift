import Foundation

/// Port of the table generation in 0x10011210..0x10011338; arithmetic uses modern Double.
/// The outer gain/control path uses modern warm saturation, not verified original output.
public final class OriginalDistortion {
    private let tables: UnsafeMutablePointer<Float>
    public init() {
        tables = .allocate(capacity: 32*256); tables.initialize(repeating: 0,count: 32*256)
        let c0 = Double(Float(0.0010405827779322863))
        let c1 = Double(Float(0.3926987648010254))
        let c2 = Double(Float(0.003067959100008011))
        for shape in 0..<32 {
            var angle=0.0, ramp=0.0
            let delta = Double(shape*shape)*c0*c1+c2
            for index in 128..<256 {
                let result = Float(0.7*(sin(angle)*256*(1-ramp)+ramp*ramp*256))
                tables[shape*256+index] = result
                tables[shape*256+256-index] = -result
                angle += delta; ramp += 1/128
            }
            tables[shape*256] = tables[shape*256+1]
        }
    }
    deinit { tables.deinitialize(count: 32*256); tables.deallocate() }
    public func tableSample(shape: Int, index: Int) -> Float {
        guard (0..<32).contains(shape), (0..<256).contains(index) else { return 0 }
        return tables[shape*256+index]
    }
    @inline(__always) internal func wet(_ input: Float, amount: Float, shape: Float) -> Float {
        let drive: Float = 1 + amount * amount * 3.5 + amount
        let x = max(-3, min(3, max(-4, min(4, input)) * drive * 0.75))
        let x2 = x * x
        let driven = x * (27 + x2) / (27 + 9 * x2)
        let position = driven * 127 + 128
        let index = min(254, Int(position)), fraction = position - Float(index)
        let row = Int(shape * 20)
        let a = tables[row * 256 + index], b = tables[row * 256 + index + 1]
        let tableOut = (a + (b - a) * fraction) / 256
        let blended = driven * (1 - 0.55 * shape) + tableOut * (0.55 * shape)
        return blended * (0.85 / sqrt(1 + amount * 2.2))
    }
    @inline(__always) public func process(_ input: Float, amount: Float, shape: Float) -> Float {
        guard input.isFinite, amount.isFinite, shape.isFinite else { return 0 }
        let amount = max(0, min(1, amount)), shape = max(0, min(1, shape))
        guard amount > 0 else { return input }
        return input * (1 - amount) + wet(input, amount: amount, shape: shape) * amount
    }
}

/// Per-instrument stereo wet filter. The original table is shared, its signal
/// history is not. Bypass clears history and preserves the exact dry samples.
public struct WarmDistortion {
    private let sampleRate: Double
    private var left: Float = 0, right: Float = 0
    private var lastShape: Float = -1, coefficient: Float = 1
    public init(sampleRate: Double) { self.sampleRate = sampleRate }
    public mutating func reset() { left = 0; right = 0 }
    @inline(__always) public mutating func process(left inputL: Float, right inputR: Float,
                                                  enabled: Bool, amount: Float, shape: Float,
                                                  table: OriginalDistortion) -> (Float, Float) {
        guard inputL.isFinite, inputR.isFinite, amount.isFinite, shape.isFinite else {
            reset(); return (0, 0)
        }
        let amount = max(0, min(1, amount)), shape = max(0, min(1, shape))
        guard enabled, amount > 0 else { reset(); return (inputL, inputR) }
        if shape != lastShape {
            coefficient = Float(1 - exp(-2 * Double.pi * Double(8000 - 3500 * shape) / sampleRate))
            lastShape = shape
        }
        left += coefficient * (table.wet(inputL, amount: amount, shape: shape) - left)
        right += coefficient * (table.wet(inputR, amount: amount, shape: shape) - right)
        return (inputL * (1 - amount) + left * amount, inputR * (1 - amount) + right * amount)
    }
}

/// Stable TPT state variable filter. Original coefficient curves are still awaiting calibration.
public struct PatternFilter {
    private let sampleRate: Double
    private var s1: Double = 0, s2: Double = 0, g: Double = 0.1, k: Double = 1, a1: Double = 1
    private var lastCutoff: Float = -1, lastQ: Float = -1
    private let cutoffSmoothing: Double
    private var smoothedCutoff: Double = 0
    private var hasCutoff = false
    public init(sampleRate: Double) {
        self.sampleRate = sampleRate
        cutoffSmoothing = 1 - exp(-1 / (sampleRate * 0.003))
    }
    public mutating func reset() { s1=0; s2=0; hasCutoff=false; lastCutoff = -1; lastQ = -1 }
    @inline(__always) public mutating func process(_ input: Float, cutoff: Float, q: Float, bandpass: Bool) -> Float {
        // A 3 ms time constant in logarithmic frequency prevents pattern steps
        // from dumping stored resonance into an impulse. Keep Q and depth intact.
        let target = Double(max(0, min(1, cutoff)))
        if !hasCutoff { smoothedCutoff=target; hasCutoff=true }
        else { smoothedCutoff += cutoffSmoothing * (target - smoothedCutoff) }
        if abs(target - smoothedCutoff) < 1e-9 { smoothedCutoff=target }
        let cutoff = Float(smoothedCutoff)
        if cutoff != lastCutoff || q != lastQ {
            let frequency = min(sampleRate*0.22,60*pow(200,Double(max(0,min(1,cutoff)))))
            g=tan(.pi*frequency/sampleRate); k=1/(0.707+Double(max(0,min(1,q)))*12)
            a1=1/(1+g*(g+k)); lastCutoff=cutoff; lastQ=q
        }
        let v3=Double(input)-s2
        let v1=a1*(s1+g*v3), v2=s2+g*v1
        s1=2*v1-s1; s2=2*v2-s2
        let output=bandpass ? v1 : v2
        if !output.isFinite { reset(); return 0 }
        return Float(output)
    }
}
public struct PCFEnvelope {
    private var remaining: Double = 0
    private var step: UInt64 = 0
    private var envelope: Float = 0, coefficient: Float = 1
    private var lastPattern = -1, lastDecay: Float = -1
    public static func decaySeconds(_ decay: Float) -> Double { 0.03 + Double(decay) * 1.2 }
    public static func cutoff(envelope: Float, frequency: Float, amount: Float, scale: Float = 0.5) -> Float {
        max(0, min(1, frequency + envelope * amount * scale))
    }
    public init() { _ = OriginalPCFPatterns.cells.count; _ = OriginalPCFPatterns.periods.count; _ = OriginalPCFPatterns.grids.count }
    public mutating func reset() { remaining=0; step=0; envelope=0; lastPattern = -1 }
    @inline(__always) public mutating func advance(pattern: Int, tempo: Double, decay: Float, sampleRate: Double) -> Float {
        let p=max(0,min(54,pattern))
        if p != lastPattern { remaining=0; step=0; lastPattern=p }
        if decay != lastDecay { coefficient=Float(exp(-1/(sampleRate*Self.decaySeconds(decay)))); lastDecay=decay }
        if remaining <= 0 {
            let encoded=OriginalPCFPatterns.cell(pattern: p,step: Int(step % UInt64(OriginalPCFPatterns.periods[p])))
            // Modern envelope interpretation of original encoded intensities; low bit is retained in source data.
            if encoded > 0 { envelope=Float(encoded & 0xfe)/120 }
            step &+= 1
            remaining += sampleRate*60/max(20,min(240,tempo))*4/Double(OriginalPCFPatterns.grids[p])
        }
        remaining -= 1; envelope *= coefficient
        return envelope
    }
}
public struct StereoCompressor {
    private var envelope: Float = 0
    private var lastThreshold: Float = .nan, lastRatio: Float = .nan
    private var linearThreshold: Float = 1, compressionExponent: Float = 0
    internal private(set) var coefficientUpdateCount: UInt64 = 0
    private let attack: Float, release: Float
    public init(sampleRate: Double) { attack=Float(exp(-1/(sampleRate*0.003))); release=Float(exp(-1/(sampleRate*0.12))) }
    public mutating func reset() { envelope=0 }
    @inline(__always) public mutating func process(left: Float, right: Float, threshold: Float, ratio: Float) -> (Float,Float) {
        let peak=max(abs(left),abs(right)); let c=peak>envelope ? attack : release
        envelope=peak+c*(envelope-peak)
        if threshold != lastThreshold || ratio != lastRatio {
            linearThreshold=pow(Float(10),(-6-30*threshold)/20)
            compressionExponent=1-1/(1+ratio*19)
            lastThreshold=threshold;lastRatio=ratio;coefficientUpdateCount &+= 1
        }
        let gain: Float = envelope>linearThreshold ? pow(linearThreshold/max(envelope,0.000001),compressionExponent) : 1
        return (left*gain,right*gain)
    }
}
public final class TempoDelay {
    private let left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>
    private let size: Int
    private var cursor=0, validSamples=0, currentFrames: Double = 0
    public init(sampleRate: Double) {
        size=Int(sampleRate*12)+2; left = .allocate(capacity: size); right = .allocate(capacity: size)
        left.initialize(repeating: 0,count: size); right.initialize(repeating: 0,count: size)
    }
    deinit { left.deinitialize(count: size);right.deinitialize(count: size);left.deallocate();right.deallocate() }
    public func reset() { cursor=0; validSamples=0; currentFrames=0 }
    @inline(__always) public func process(left inL: Float, right inR: Float, frames: Double, feedback: Float, pan: Float) -> (Float,Float) {
        let target=max(1,min(Double(size-2),frames))
        if currentFrames == 0 { currentFrames=target }
        else { currentFrames += (target-currentFrames)*0.002 }
        let whole=Int(currentFrames), fraction=Float(currentFrames-Double(whole))
        let index=(cursor-whole+size)%size, previous=(index-1+size)%size
        let a0: Float = whole <= validSamples ? left[index] : 0
        let b0: Float = whole <= validSamples ? right[index] : 0
        let a1: Float = whole+1 <= validSamples ? left[previous] : 0
        let b1: Float = whole+1 <= validSamples ? right[previous] : 0
        let a=a0+fraction*(a1-a0), b=b0+fraction*(b1-b0)
        let fb=max(0,min(0.9,feedback))
        left[cursor]=inL+a*fb;right[cursor]=inR+b*fb;cursor=(cursor+1)%size; validSamples=min(size,validSamples+1)
        let p=max(0,min(1,pan)), balanceL=min(1,2*(1-p)),balanceR=min(1,2*p)
        return (a*balanceL,b*balanceR)
    }
}
/// Linked stereo sample-peak protection. Not a certified intersample true-peak limiter.
public struct OutputGuard {
    public static let ceiling: Float = 0.8912509 // -1 dBFS sample-peak headroom
    public private(set) var gain: Float = 1
    private let release: Float
    public init(sampleRate: Double) { release=Float(exp(-1/(sampleRate*0.05))) }
    public mutating func reset() { gain=1 }
    @inline(__always) public mutating func process(left: Float, right: Float) -> (Float,Float) {
        guard left.isFinite,right.isFinite else { gain=1;return (0,0) }
        let peak=max(abs(left),abs(right))
        let required = peak>Self.ceiling ? (Self.ceiling-Float.ulpOfOne)/peak : 1
        gain = required < gain ? required : min(required,1-release*(1-gain))
        return (left*gain,right*gain)
    }
}
