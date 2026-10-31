import RedbirdCore
import SwiftUI

@MainActor struct SongAutomationPanel: View {
    static let collapsedHeight: CGFloat = 30
    @ObservedObject var state: SongAutomationState
    @State private var expanded: Bool = {
        UserDefaults.standard.object(forKey: "rackSongAutomationExpanded") as? Bool ?? false
    }()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Button {
                    expanded.toggle()
                    UserDefaults.standard.set(expanded, forKey: "rackSongAutomationExpanded")
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        Text("Song Automation")
                    }.font(.system(size: 13, weight: .bold, design: .monospaced))
                }
                .buttonStyle(.plain)
                .accessibilityValue(expanded ? "aufgeklappt" : "eingeklappt")
                Text(statusText).font(.system(size: 10))
                    .foregroundStyle(state.activeMask != 0 ? RackDesign.red : RackDesign.amber)
                Spacer(minLength: 8)
                Button("Rückgängig") { state.undo() }
                    .buttonStyle(RackButtonStyle(compact: true, height: 22))
                    .disabled(!state.canUndo || state.editingBlocked)
                    .accessibilityLabel("Automation rückgängig")
                Button("Wiederholen") { state.redo() }
                    .buttonStyle(RackButtonStyle(compact: true, height: 22))
                    .disabled(!state.canRedo || state.editingBlocked)
                    .accessibilityLabel("Automation wiederholen")
            }.padding(.horizontal, 24).frame(height: Self.collapsedHeight)

            if expanded {
                VStack(alignment: .leading, spacing: 5) {
                    Text("REC vorbereiten, Song starten und Regler bewegen. Ein Durchlauf bis Stop oder Song-Ende – auch bei Loop.")
                        .font(.system(size: 10.5)).foregroundStyle(Color.gray)
                    ForEach(state.areas) { area in
                        SongAutomationAreaRow(state: state, area: area)
                    }
                    Text("Nur bewegte Regler werden aufgenommen. AUTO schaltet gespeicherte Automation unabhängig je Bereich ein oder aus.")
                        .font(.system(size: 10)).foregroundStyle(Color.gray)
                }.padding(.horizontal, 24).padding(.bottom, 10)
            }
            if let problem = state.problem {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(problem).font(.system(size: 11)).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }.foregroundStyle(RackDesign.amber).padding(.horizontal, 24).padding(.bottom, 10)
                    .accessibilityElement(children: .combine)
            } else if state.overflowCount > 0 {
                Text("Aufnahmepuffer voll: Automation gestoppt. Bereits erfasste Änderungen bleiben erhalten.")
                    .font(.system(size: 11)).foregroundStyle(RackDesign.amber)
                    .padding(.horizontal, 24).padding(.bottom, 10)
            }
        }
        .foregroundStyle(Color(white: 0.86))
        .frame(width: RackDesignLayout.width)
        .modifier(RackPanelSurface())
    }

    private var statusText: String {
        if state.pendingMask != 0 { return "Aufnahme wird gesichert …" }
        if state.activeMask != 0 { return "Aufnahme läuft" }
        if state.armedMask != 0 { return state.playingSong ? "Bereit · Regler bewegen" : "Bereit · nur im Song-Modus" }
        return "Regler-Aufnahme · fünf Bereiche"
    }
}

@MainActor private struct SongAutomationAreaRow: View {
    @ObservedObject var state: SongAutomationState
    let area: SongAutomationState.Area

    var body: some View {
        HStack(spacing: 12) {
            Text(title).font(.system(size: 12, weight: .bold, design: .monospaced)).frame(width: 110, alignment: .leading)
            Button("AUTO") { state.setEnabled(owner: area.owner, enabled: !area.enabled) }
                .buttonStyle(RackButtonStyle(selected: area.enabled, tint: RackDesign.amber, compact: true, height: 26))
                .disabled(state.isPending(area.owner))
                .accessibilityLabel("\(title) Automation wiedergeben")
                .accessibilityValue(area.enabled ? "an" : "aus")
                .help("Automation wiedergeben; Ausschalten behält den aktuellen Klang")
            Button("REC") { state.setArmed(owner: area.owner, armed: !state.isArmed(area.owner)) }
                .buttonStyle(RackButtonStyle(selected: state.isArmed(area.owner), tint: RackDesign.red, compact: true, height: 26))
                .disabled(state.isPending(area.owner))
                .accessibilityLabel("\(title) Regler-Aufnahme vorbereiten")
                .accessibilityValue(state.isArmed(area.owner) ? "an" : "aus")
                .help("Aktiviert AUTO. Aufgenommen werden nur tatsächliche Regleränderungen während Song-Wiedergabe")
            Text("\(area.laneCount) Regler · \(area.pointCount) Punkte")
                .font(.system(size: 10, design: .monospaced)).foregroundStyle(Color.gray).monospacedDigit()
            Spacer(minLength: 8)
            Text(state.isPending(area.owner) ? "SICHERN …" : state.isActive(area.owner) ? "AUFNAHME" : state.isArmed(area.owner) ? "BEREIT" : "")
                .font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(RackDesign.red)
            Button { state.clear(owner: area.owner) } label: { Image(systemName: "trash") }
                .buttonStyle(RackButtonStyle(compact: true, height: 26))
                .disabled(area.laneCount == 0 || state.editingBlocked)
                .accessibilityLabel("\(title) Automation löschen")
                .help("Automation dieses Bereichs löschen; rückgängig möglich")
        }
        .padding(.horizontal, 12).padding(.vertical, 5)
        .background(RackDesign.graphite).clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private var title: String {
        switch area.owner {
        case .synthOne: return "Synth 1"
        case .synthTwo: return "Synth 2"
        case .tr808: return "TR-808"
        case .tr909: return "TR-909"
        case .fxMaster: return "FX / Master"
        }
    }
}
