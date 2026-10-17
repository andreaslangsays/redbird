import SwiftUI
import Combine

@MainActor struct RackFader: View {
    let binding: Binding<Float>
    let height: CGFloat
    let title: String
    let defaultValue: Float
    @StateObject private var observer: ParameterValueObserver
    @State private var tracking = false

    init(_ title: String = "", value: Binding<Float>, publisher: AnyPublisher<Float, Never>, height: CGFloat = 70, defaultValue: Float = 0.8) {
        self.title = title; self.binding = value; self.height = height; self.defaultValue = defaultValue
        _observer = StateObject(wrappedValue: ParameterValueObserver(initial: value.wrappedValue, publisher: publisher))
    }

    var body: some View {
        VStack(spacing: 5) {
            if !title.isEmpty { Text(title).font(.system(size: 9, weight: .medium)) }
            ZStack(alignment: .top) {
                Canvas { context, size in
                    for tick in 0...8 {
                        let position = CGFloat(tick) * (height - 8) / 8 + 4
                        var marks = Path()
                        marks.move(to: CGPoint(x: 0, y: position)); marks.addLine(to: CGPoint(x: 6, y: position))
                        marks.move(to: CGPoint(x: size.width - 6, y: position)); marks.addLine(to: CGPoint(x: size.width, y: position))
                        context.stroke(marks, with: .color(Color.white.opacity(0.3)), lineWidth: 0.7)
                    }
                }
                RoundedRectangle(cornerRadius: 2).fill(Color.black).frame(width: 4, height: height)
                VStack(spacing: 1) {
                    Rectangle().fill(Color.white.opacity(0.6)).frame(height: 1)
                    Rectangle().fill(Color.black.opacity(0.65)).frame(height: 1)
                    Rectangle().fill(Color.white.opacity(0.6)).frame(height: 1)
                }.padding(.horizontal, 3).frame(width: 24, height: 13)
                    .background(LinearGradient(colors: [Color(white: 0.86), Color(white: 0.43), Color(white: 0.64)], startPoint: .top, endPoint: .bottom))
                    .overlay(Rectangle().stroke(Color.black, lineWidth: 1))
                    .offset(y: (1 - CGFloat(observer.value)) * (height - 13))
            }.frame(width: 28, height: height)
                .contentShape(Rectangle())
                .overlay(NativeControlSurface(kind: .fader(height: Double(height)), logicalHeight: height, value: Binding(get: { observer.value }, set: { binding.wrappedValue = $0 }), defaultValue: defaultValue, onTrackingChanged: { tracking = $0 }))
                .overlay(alignment: .top) {
                    if tracking {
                        Text("\(Int((observer.value * 100).rounded())) %").font(.system(size: 10, design: .monospaced))
                            .padding(4).background(Color.black).foregroundStyle(RackDesign.cyan).fixedSize().offset(y: -24)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(title.isEmpty ? "Lautstärke" : title)
                .accessibilityValue("\(Int((observer.value * 100).rounded())) Prozent")
                .accessibilityAdjustableAction { direction in binding.wrappedValue = max(0, min(1, observer.value + (direction == .increment ? 0.02 : -0.02))) }
        }
    }
}
