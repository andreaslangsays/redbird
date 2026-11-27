import Foundation


/// Instrument slots in the TR-909 rhythm composer
public enum TR909Instrument: Int, CaseIterable, Identifiable {
    case accent = 0          // AC
    case bassDrum = 1        // BD
    case snareDrum = 2       // SD
    case lowTom = 3          // LT
    case midTom = 4          // MT
    case hiTom = 5           // HT
    case rimShot = 6         // RS
    case clap = 7            // CP
    case closedHiHat = 8     // CH
    case openHiHat = 9       // OH
    case crashCymbal = 10    // CC
    case rideCymbal = 11     // RC
    
    public var id: Int { rawValue }
    
    public var label: String {
        switch self {
        case .accent: return "AC"
        case .bassDrum: return "BD"
        case .snareDrum: return "SD"
        case .lowTom: return "LT"
        case .midTom: return "MT"
        case .hiTom: return "HT"
        case .rimShot: return "RS"
        case .clap: return "CP"
        case .closedHiHat: return "CH"
        case .openHiHat: return "OH"
        case .crashCymbal: return "CC"
        case .rideCymbal: return "RC"
        }
    }
}

/// Up to 64-step matrix pattern for TR-909 (supports 0=off, 1=soft, 2=accent, 3=low flam, 4=high flam)
public struct TR909Pattern: Codable, Equatable {
    public static let stepCapacity = 64
    public var steps: [[UInt8]] // 12 instruments x 64 retained steps
    public var stepCount: Int // 1...64, independently stored per slot
    public var isTriplet: Bool
    
    public init(
        steps: [[UInt8]] = (0..<12).map { _ in [UInt8](repeating: 0, count: Self.stepCapacity) },
        stepCount: Int = 16,
        isTriplet: Bool = false
    ) {
        self.steps = Self.expandLegacySteps(steps)
        self.stepCount = stepCount
        self.isTriplet = isTriplet
    }
    
    public func getStep(instrument: Int, step: Int) -> UInt8 {
        guard instrument >= 0 && instrument < 12, step >= 0 && step < Self.stepCapacity else { return 0 }
        return steps[instrument][step]
    }
    
    public mutating func setStep(instrument: Int, step: Int, value: UInt8) {
        guard instrument >= 0 && instrument < 12, step >= 0 && step < Self.stepCapacity else { return }
        steps[instrument][step] = value
    }
    
    /// Cycles step according to Redbird manual:
    /// If flam button is active: 0 -> 3 -> 0
    /// Otherwise: 0 -> 1 -> 2 -> 0
    public mutating func cycleStep(instrument: Int, step: Int, flamMode: Bool) {
        guard instrument >= 0 && instrument < 12, step >= 0 && step < Self.stepCapacity else { return }
        let current = steps[instrument][step]
        if flamMode {
            steps[instrument][step] = (current >= 3) ? 0 : 3
        } else {
            switch current {
            case 0: steps[instrument][step] = 1
            case 1: steps[instrument][step] = 2
            default: steps[instrument][step] = 0
            }
        }
    }
    
    /// Direct hit setting from Redbird manual shortcuts (Cmd/Option keys):
    /// Sets to target value, or toggles off if already at target value
    public mutating func setStepDirect(instrument: Int, step: Int, targetValue: UInt8) {
        guard instrument >= 0 && instrument < 12, step >= 0 && step < Self.stepCapacity else { return }
        let current = steps[instrument][step]
        if current == targetValue {
            steps[instrument][step] = 0
        } else {
            steps[instrument][step] = targetValue
        }
    }


    private static func expandLegacySteps(_ steps: [[UInt8]]) -> [[UInt8]] {
        steps.map { row in row.count == 16 ? row + Array(repeating: 0, count: stepCapacity - 16) : row }
    }
    private enum CodingKeys: String, CodingKey { case steps, stepCount, isTriplet }
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        steps = Self.expandLegacySteps(try container.decode([[UInt8]].self, forKey: .steps))
        stepCount = try container.decodeIfPresent(Int.self, forKey: .stepCount) ?? 16
        isTriplet = try container.decodeIfPresent(Bool.self, forKey: .isTriplet) ?? false
    }
    public static func empty() -> TR909Pattern {
        TR909Pattern()
    }
}

/// Dedicated reactive state model for TR-909 Rhythm Composer Rack Unit
