import SwiftUI
import Combine
import RedbirdCore

/// Only the three continuous cutoff controls invalidate the curve. Meter and
/// playhead updates never drive preview generation or drawing.
@MainActor struct PCFPreviewView: View {
    let backend: SoundEngineBackend
    let pattern: Int
    let bpm: Double
    let sampleRate: Double
    @StateObject private var frequency: ParameterValueObserver
    @StateObject private var amount: ParameterValueObserver
    @StateObject private var decay: ParameterValueObserver

    init(state: MasterFXState, backend: SoundEngineBackend, bpm: Double, sampleRate: Double = 48000) {
        self.backend = backend; self.pattern = state.pcfPattern; self.bpm = bpm; self.sampleRate = sampleRate
        _frequency = StateObject(wrappedValue: ParameterValueObserver(initial: state.pcfFreq, publisher: state.$pcfFreq.eraseToAnyPublisher()))
        _amount = StateObject(wrappedValue: ParameterValueObserver(initial: state.pcfAmt, publisher: state.$pcfAmt.eraseToAnyPublisher()))
        _decay = StateObject(wrappedValue: ParameterValueObserver(initial: state.pcfDec, publisher: state.$pcfDec.eraseToAnyPublisher()))
    }
    var body: some View {
        let preview = PCFPreview.make(backend: backend, pattern: pattern, bpm: bpm,
                                      frequency: frequency.value, amount: amount.value, decay: decay.value, sampleRate: sampleRate)
        VStack(spacing: 3) {
            Canvas { context, size in
                let inset: CGFloat = 2
                let width = max(0, size.width - 2 * inset), height = max(0, size.height - 2 * inset)
                func x(_ beat: Double) -> CGFloat { inset + width * beat / preview.durationBeats }
                func y(_ opening: Double) -> CGFloat { inset + height * (1 - opening) }
                var guides = Path()
                for beat in preview.triggerBeats {
                    guides.move(to: CGPoint(x: x(beat), y: inset))
                    guides.addLine(to: CGPoint(x: x(beat), y: inset + height))
                }
                context.stroke(guides, with: .color(RackDesign.cyan.opacity(0.22)), style: StrokeStyle(lineWidth: 0.5, dash: [2, 2]))
                var curve = Path()
                for (index, point) in preview.points.enumerated() {
                    let location = CGPoint(x: x(point.beat), y: y(point.opening))
                    if index == 0 { curve.move(to: location) } else { curve.addLine(to: location) }
                }
                context.stroke(curve, with: .color(RackDesign.cyan), lineWidth: 1.3)
            }
            .frame(height: 43)
            .background(Color.black.opacity(0.7))
            .overlay(Rectangle().stroke(Color.white.opacity(0.12), lineWidth: 0.5))
            HStack {
                Text("0")
                Spacer(minLength: 0)
                Text("\(preview.durationBeats, specifier: "%g") BEATS")
            }
            .font(.system(size: 8, design: .monospaced))
            .foregroundStyle(Color(white: 0.65))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("PCF Filteröffnungsverlauf")
        .accessibilityValue("Pattern \(pattern + 1), \(preview.durationBeats.formatted()) Beats, \(preview.triggerBeats.count) Trigger")
    }
}
