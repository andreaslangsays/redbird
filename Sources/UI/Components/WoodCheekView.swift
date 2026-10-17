import RedbirdCore
import SwiftUI

public struct WoodCheekView: View {
    public let width: CGFloat
    public let isLeft: Bool
    
    public init(width: CGFloat = 16, isLeft: Bool = true) {
        self.width = width
        self.isLeft = isLeft
    }
    
    public var body: some View {
        ZStack {
            // Rich Rosewood / Walnut gradient
            LinearGradient(
                colors: isLeft ? [
                    Color(red: 0.28, green: 0.12, blue: 0.08),
                    Color(red: 0.42, green: 0.18, blue: 0.12),
                    Color(red: 0.32, green: 0.14, blue: 0.09),
                    Color(red: 0.18, green: 0.08, blue: 0.05)
                ] : [
                    Color(red: 0.18, green: 0.08, blue: 0.05),
                    Color(red: 0.32, green: 0.14, blue: 0.09),
                    Color(red: 0.42, green: 0.18, blue: 0.12),
                    Color(red: 0.28, green: 0.12, blue: 0.08)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            .overlay {
                Canvas { context, size in
                    for strand in 0..<Int(width * 3) {
                        var grain = Path()
                        for segment in 0...32 {
                            let position = CGFloat(segment) * size.height / 32
                            let horizontal = CGFloat(strand) / 3 + sin(position / 90 + CGFloat(strand) * 1.7) * 0.7
                            if segment == 0 { grain.move(to: CGPoint(x: horizontal, y: position)) }
                            else { grain.addLine(to: CGPoint(x: horizontal, y: position)) }
                        }
                        context.stroke(grain, with: .color(Color.black.opacity(strand % 3 == 0 ? 0.2 : 0.08)), lineWidth: 0.4)
                    }
                }.allowsHitTesting(false)
            }
            
            // Rack mounting screws (top and bottom)
            VStack {
                RackScrewView()
                    .padding(.top, 16)
                Spacer()
                RackScrewView()
                    .padding(.bottom, 16)
            }
        }
        .frame(width: width)
    }
}

private struct RackScrewView: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(Color(white: 0.35))
                .frame(width: 8, height: 8)
            
            Rectangle()
                .fill(Color.black.opacity(0.8))
                .frame(width: 5, height: 1.2)
        }
    }
}
