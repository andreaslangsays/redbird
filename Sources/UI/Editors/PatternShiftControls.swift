import SwiftUI

/// No arrow shortcuts: piano navigation and computer-keyboard playing keep priority.
@MainActor struct PatternShiftControls: View {
    let shift: (Int) -> Bool
    @State private var failed = false

    var body: some View {
        HStack(spacing: 3) {
            button(steps: -1, symbol: "arrow.left", direction: "links")
            button(steps: 1, symbol: "arrow.right", direction: "rechts")
        }
        .fixedSize()
        .alert("Pattern konnte nicht verschoben werden", isPresented: $failed) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("Die Verschiebung würde das Notenlimit überschreiten oder enthält ungültige Notendaten. Das Pattern bleibt unverändert.")
        }
    }

    private func button(steps: Int, symbol: String, direction: String) -> some View {
        Button { failed = !shift(steps) } label: {
            Image(systemName: symbol).frame(width: 14)
        }
        .accessibilityLabel("Pattern einen Schritt zyklisch nach \(direction)")
        .help("Ganzes Pattern einen Schritt nach \(direction) verschieben; am Rand zyklisch fortsetzen")
    }
}
