import RedbirdCore
import SwiftUI

public enum LEDColor: Equatable {
    case red
    case green
    case yellow
    case orange
    
    var litColor: Color {
        switch self {
        case .red: return Color(red: 1.0, green: 0.18, blue: 0.18)
        case .green: return Color(red: 0.25, green: 1.0, blue: 0.3)
        case .yellow: return Color(red: 1.0, green: 0.88, blue: 0.15)
        case .orange: return Color(red: 1.0, green: 0.55, blue: 0.10)
        }
    }
    
    var unlitColor: Color {
        switch self {
        case .red: return Color(red: 0.32, green: 0.05, blue: 0.05)
        case .green: return Color(red: 0.05, green: 0.26, blue: 0.08)
        case .yellow: return Color(red: 0.28, green: 0.22, blue: 0.05)
        case .orange: return Color(red: 0.30, green: 0.15, blue: 0.05)
        }
    }
}

public struct RetroLED: View {
    public let isOn: Bool
    public let color: LEDColor
    public let diameter: CGFloat
    
    public init(isOn: Bool, color: LEDColor = .red, diameter: CGFloat = 8) {
        self.isOn = isOn
        self.color = color
        self.diameter = diameter
    }
    
    public var body: some View {
        Circle()
            .fill(isOn ? color.litColor : color.unlitColor)
            .frame(width: diameter, height: diameter)
    }
}
