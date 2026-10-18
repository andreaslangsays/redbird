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
        ZStack {
            // Dark recessed outer socket
            Circle()
                .fill(Color.black.opacity(0.8))
                .frame(width: diameter + 2.5, height: diameter + 2.5)
            
            // Machined metallic bezel ring
            Circle()
                .stroke(
                    LinearGradient(
                        colors: [Color(white: 0.45), Color(white: 0.15), Color(white: 0.35)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.0
                )
                .frame(width: diameter + 1.5, height: diameter + 1.5)
            
            // Convex LED Core
            Circle()
                .fill(
                    RadialGradient(
                        colors: isOn
                            ? [Color.white.opacity(0.95), color.litColor, color.litColor.opacity(0.85)]
                            : [color.unlitColor.opacity(0.8), color.unlitColor, Color.black.opacity(0.6)],
                        center: .init(x: 0.38, y: 0.38),
                        startRadius: 0,
                        endRadius: diameter * 0.55
                    )
                )
                .frame(width: diameter, height: diameter)
                .shadow(color: isOn ? color.litColor.opacity(0.85) : .clear, radius: max(2, diameter * 0.45))
            
            // Specular glass highlight reflection
            Circle()
                .fill(Color.white.opacity(isOn ? 0.85 : 0.25))
                .frame(width: diameter * 0.35, height: diameter * 0.22)
                .offset(x: -diameter * 0.16, y: -diameter * 0.18)
        }
        .frame(width: diameter + 2.5, height: diameter + 2.5)
    }
}
