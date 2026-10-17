import Foundation


/// Instrument slots in the TR-808 rhythm composer
public enum TR808Instrument: Int, CaseIterable, Identifiable {
    case accent = 0          // AC
    case bassDrum = 1        // BD
    case snareDrum = 2       // SD
    case lowTom = 3          // LT (Low Tom / Low Conga)
    case midTom = 4          // MT (Mid Tom / Mid Conga)
    case hiTom = 5           // HT (High Tom / High Conga)
    case rimShot = 6         // RS (Rim Shot / Claves)
    case clap = 7            // CP (Hand Clap / Maracas)
    case cowbell = 8         // CB
    case cymbal = 9          // CY
    case openHiHat = 10      // OH
    case closedHiHat = 11    // CH
    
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
        case .cowbell: return "CB"
        case .cymbal: return "CY"
        case .openHiHat: return "OH"
        case .closedHiHat: return "CH"
        }
    }
}

/// Up to 64-step matrix pattern for TR-808
public struct TR808Pattern: Codable, Equatable {
    public static let stepCapacity = 64
    public var steps: [[Bool]] // 12 instruments x 64 retained steps
    public var stepCount: Int // 1...64, independently stored per slot
    public var isTriplet: Bool
    
    public init(
        steps: [[Bool]] = (0..<12).map { _ in [Bool](repeating: false, count: Self.stepCapacity) },
        stepCount: Int = 16,
        isTriplet: Bool = false
    ) {
        self.steps = Self.expandLegacySteps(steps)
        self.stepCount = stepCount
        self.isTriplet = isTriplet
    }
    
    public func isStepTriggered(instrument: Int, step: Int) -> Bool {
        guard instrument >= 0 && instrument < 12, step >= 0 && step < Self.stepCapacity else { return false }
        return steps[instrument][step]
    }
    
    public mutating func toggleStep(instrument: Int, step: Int) {
        guard instrument >= 0 && instrument < 12, step >= 0 && step < Self.stepCapacity else { return }
        steps[instrument][step].toggle()
    }
    
    public mutating func setStep(instrument: Int, step: Int, on: Bool) {
        guard instrument >= 0 && instrument < 12, step >= 0 && step < Self.stepCapacity else { return }
        steps[instrument][step] = on
    }
    

    private static func expandLegacySteps(_ steps: [[Bool]]) -> [[Bool]] {
        steps.map { row in row.count == 16 ? row + Array(repeating: false, count: stepCapacity - 16) : row }
    }
    private enum CodingKeys: String, CodingKey { case steps, stepCount, isTriplet }
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        steps = Self.expandLegacySteps(try container.decode([[Bool]].self, forKey: .steps))
        stepCount = try container.decodeIfPresent(Int.self, forKey: .stepCount) ?? 16
        isTriplet = try container.decodeIfPresent(Bool.self, forKey: .isTriplet) ?? false
    }
    public static func empty() -> TR808Pattern {
        TR808Pattern()
    }
}

/// Dedicated reactive state model for TR-808 Rhythm Composer Rack Unit
