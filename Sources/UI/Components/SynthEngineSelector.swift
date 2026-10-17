import SwiftUI
import RedbirdCore

/// The panel's discrete observer owns invalidation; continuous synth controls
/// must never subscribe this selector to the entire instrument model.
@MainActor struct SynthEngineSelector: View {
    let state: TB303State
    let kind: SynthEngineKind
    var large = false
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Spur-Engine").font(.system(size: large ? 10 : 7, weight: .semibold))
            RackPopupMenu(kind.title, width: large ? 200 : 110, items: SynthEngineKind.allCases.map { kind in
                RackPopupItem(kind.title) { state.engineKind = kind }
            })
        }
        .accessibilityLabel("Spur-Engine Synth \(state.unitId)")
    }
}
