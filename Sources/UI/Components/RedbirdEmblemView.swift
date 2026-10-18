import SwiftUI
import RedbirdCore

/// Dynamic Redbird emblem constructed from jagged sawtooth & square waveforms,
/// with an analog potentiometer knob eye and glowing amber horn beak.
public struct RedbirdEmblemView: View {
    public let size: CGFloat
    public let glow: Bool
    
    public init(size: CGFloat = 36, glow: Bool = true) {
        self.size = size
        self.glow = glow
    }
    
    public var body: some View {
        Canvas { context, canvasSize in
            let w = canvasSize.width
            let h = canvasSize.height
            let scale = min(w, h) / 100.0
            
            // Transform context to center/scale (100x100 reference canvas)
            let offsetX = (w - 100 * scale) / 2
            let offsetY = (h - 100 * scale) / 2
            
            // 1. Glowing Amber Horn Beak (pointing right)
            var beak = Path()
            beak.move(to: CGPoint(x: 74, y: 44))
            beak.addLine(to: CGPoint(x: 88, y: 47))
            beak.addLine(to: CGPoint(x: 74, y: 52))
            beak.closeSubpath()
            
            let scaledBeak = beak.applying(CGAffineTransform(scaleX: scale, y: scale).concatenating(CGAffineTransform(translationX: offsetX, y: offsetY)))
            
            // Soft amber glow
            if glow {
                context.fill(scaledBeak, with: .color(Color(red: 1.0, green: 0.65, blue: 0.1).opacity(0.85)))
            }
            context.fill(scaledBeak, with: .color(Color(red: 1.0, green: 0.78, blue: 0.22)))
            
            // 2. Jagged Synthesizer Waveform Body & Wings (Sawtooth & Square Wave)
            var bodyPath = Path()
            // Upper wing (sawtooth profile flying right)
            bodyPath.move(to: CGPoint(x: 14, y: 36))
            bodyPath.addLine(to: CGPoint(x: 32, y: 41))
            bodyPath.addLine(to: CGPoint(x: 23, y: 47))
            bodyPath.addLine(to: CGPoint(x: 43, y: 51))
            bodyPath.addLine(to: CGPoint(x: 35, y: 56))
            bodyPath.addLine(to: CGPoint(x: 54, y: 59))
            
            // Head crest
            bodyPath.addLine(to: CGPoint(x: 58, y: 37))
            bodyPath.addLine(to: CGPoint(x: 64, y: 41))
            bodyPath.addLine(to: CGPoint(x: 72, y: 39))
            
            // Head surround curve around the knob eye
            bodyPath.addArc(center: CGPoint(x: 65, y: 48), radius: 10.5, startAngle: .degrees(-70), endAngle: .degrees(120), clockwise: false)
            
            // Lower body (square-wave steps)
            bodyPath.addLine(to: CGPoint(x: 64, y: 64))
            bodyPath.addLine(to: CGPoint(x: 57, y: 64))
            bodyPath.addLine(to: CGPoint(x: 57, y: 72))
            bodyPath.addLine(to: CGPoint(x: 50, y: 72))
            bodyPath.addLine(to: CGPoint(x: 50, y: 62))
            bodyPath.addLine(to: CGPoint(x: 43, y: 62))
            bodyPath.addLine(to: CGPoint(x: 43, y: 78))
            bodyPath.addLine(to: CGPoint(x: 34, y: 78))
            bodyPath.addLine(to: CGPoint(x: 34, y: 68))
            bodyPath.addLine(to: CGPoint(x: 22, y: 84))
            bodyPath.addLine(to: CGPoint(x: 29, y: 66))
            bodyPath.addLine(to: CGPoint(x: 14, y: 36))
            
            // Internal waveform ribs (saw & square teeth inside the chest)
            var ribPath = Path()
            ribPath.move(to: CGPoint(x: 28, y: 42))
            ribPath.addLine(to: CGPoint(x: 32, y: 58))
            ribPath.addLine(to: CGPoint(x: 38, y: 45))
            ribPath.addLine(to: CGPoint(x: 42, y: 63))
            ribPath.addLine(to: CGPoint(x: 48, y: 48))
            ribPath.addLine(to: CGPoint(x: 52, y: 66))
            ribPath.addLine(to: CGPoint(x: 56, y: 52))

            let t = CGAffineTransform(scaleX: scale, y: scale).concatenating(CGAffineTransform(translationX: offsetX, y: offsetY))
            let scaledBody = bodyPath.applying(t)
            let scaledRibs = ribPath.applying(t)
            
            // Red shadow & bloom
            if glow {
                context.stroke(scaledBody, with: .color(Color(red: 0.95, green: 0.18, blue: 0.12).opacity(0.4)), lineWidth: 3.5 * scale)
                context.stroke(scaledRibs, with: .color(Color(red: 0.95, green: 0.18, blue: 0.12).opacity(0.4)), lineWidth: 3.0 * scale)
            }
            
            // Primary rich crimson red waveform stroke
            let crimson = Color(red: 0.92, green: 0.16, blue: 0.12)
            context.fill(scaledBody, with: .color(Color(red: 0.20, green: 0.05, blue: 0.04)))
            context.stroke(scaledBody, with: .color(crimson), lineWidth: 2.2 * scale)
            context.stroke(scaledRibs, with: .color(crimson), lineWidth: 2.0 * scale)
            
            // 3. Eye: Analog Potentiometer Rotary Knob with Red Notch
            let eyeCenter = CGPoint(x: 65 * scale + offsetX, y: 48 * scale + offsetY)
            let eyeRadius = 7.5 * scale
            
            // Outer knurled rim
            let eyeRect = CGRect(x: eyeCenter.x - eyeRadius, y: eyeCenter.y - eyeRadius, width: eyeRadius * 2, height: eyeRadius * 2)
            context.fill(Path(ellipseIn: eyeRect), with: .color(Color(white: 0.12)))
            context.stroke(Path(ellipseIn: eyeRect), with: .color(Color(white: 0.45)), lineWidth: 0.8 * scale)
            
            // Spun aluminum knob cap
            let capRect = eyeRect.insetBy(dx: 1.5 * scale, dy: 1.5 * scale)
            let grad = Gradient(colors: [Color(white: 0.75), Color(white: 0.35), Color(white: 0.65), Color(white: 0.25)])
            context.fill(Path(ellipseIn: capRect), with: .linearGradient(grad, startPoint: CGPoint(x: capRect.minX, y: capRect.minY), endPoint: CGPoint(x: capRect.maxX, y: capRect.maxY)))
            
            // Red position indicator notch
            var notch = Path()
            notch.move(to: eyeCenter)
            let notchAngle: CGFloat = -40 * .pi / 180
            notch.addLine(to: CGPoint(x: eyeCenter.x + cos(notchAngle) * eyeRadius * 0.9, y: eyeCenter.y + sin(notchAngle) * eyeRadius * 0.9))
            context.stroke(notch, with: .color(Color(red: 1.0, green: 0.2, blue: 0.15)), lineWidth: 1.4 * scale)
        }
        .frame(width: size, height: size)
    }
}
