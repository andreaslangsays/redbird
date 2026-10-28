import SwiftUI
import RedbirdCore

@MainActor struct SynthQuantizationControls: View {
    let state: TB303State
    @ObservedObject var actions: SynthQuantizationActions
    let selectedNoteID: UInt32?
    var showsGrid = false
    @State private var quantizeLengths = false

    var body: some View {
        HStack(spacing: 6) {
            if showsGrid {
                RackPopupMenu("Snap: \(state.snap.title)", width: 105, items: SynthSnap.allCases.map { grid in
                    RackPopupItem(grid.title) { state.snap = grid }
                })
                .accessibilityLabel("Snap Synth \(state.unitId)")
            }
            Menu("Quantisieren") {
                Button("Ganzes Pattern quantisieren") {
                    actions.quantize(selectedNoteID: nil, quantizeLengths: quantizeLengths)
                }
                .disabled(state.snap == .off)
                Button("Ausgewählte Note quantisieren") {
                    guard let selectedNoteID else { return }
                    actions.quantize(selectedNoteID: selectedNoteID, quantizeLengths: quantizeLengths)
                }
                .disabled(state.snap == .off || selectedNoteID == nil)
                Divider()
                Toggle("Auch Notenlängen quantisieren", isOn: $quantizeLengths)
            }
            .fixedSize()
            .help(state.snap == .off ? "Zuerst ein Snap-Raster wählen" : "Notenanfänge auf \(state.snap.title) setzen; Ziel und Längenoption im Menü")
            Button { actions.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .disabled(!actions.canUndo)
                .accessibilityLabel("Letzte Quantisierung zurücknehmen")
                .help("Letzte Quantisierung zurücknehmen; nur solange keine neue Bearbeitung oder Auswahl erfolgt ist")
        }
        .onChange(of: selectedNoteID) { _ in actions.selectionChanged() }
    }
}
