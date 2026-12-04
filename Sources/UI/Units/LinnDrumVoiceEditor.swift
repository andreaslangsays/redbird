import SwiftUI
import RedbirdCore

@MainActor struct LinnDrumVoiceEditor: View {
    @ObservedObject var state: TR909State
    let audition: (Int) -> Void
    @Environment(\.dismiss) private var dismiss

    private var era: Int { state.engineKind.eraIndex }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            eraAndKitBar
            Divider()
            voiceList
            Divider()
            footer
        }
        .padding(20)
        .frame(width: 780)
        .modifier(RackPanelSurface())
        .buttonStyle(RackButtonStyle())
        .tint(RackDesign.orange)
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text("LinnDrum Sound- & PROM-Editor")
                        .font(.title3.bold())
                    Text(state.engineKind.shortTitle)
                        .font(.system(size: 11, weight: .heavy, design: .monospaced))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(RackDesign.amber.opacity(0.22))
                        .foregroundStyle(RackDesign.amber)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                Text(state.engineKind.hardwareSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Fertig") { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
    }

    private var eraAndKitBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Maschine")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 64, alignment: .leading)
                ForEach([Drum909EngineKind.linn1980, .linn1982, .linn1984]) { kind in
                    Button(kind.title) {
                        state.setLinnEngine(kind)
                    }
                    .buttonStyle(RackButtonStyle(selected: state.engineKind == kind, tint: RackDesign.amber, compact: true))
                }
                Spacer()
            }
            HStack(spacing: 8) {
                Text("PROM-Kit")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 64, alignment: .leading)
                kitMenu
                Button("Percussion (Congas · CB · Cab · Tamb)") {
                    state.applyLinnPercussionSet()
                }
                .buttonStyle(RackButtonStyle(selected: LinnDrumCatalog.isPercussionSet(state.linnChipIDs, era: era), tint: RackDesign.orange, compact: true))
                .help("Belegt LT/MT/HT/RS/CP mit Conga Lo, Conga Hi, Cowbell, Cabasa und Tambourine")
                Spacer()
                Button("Werk-EPROMs") {
                    state.applyLinnKit(nil)
                }
                .buttonStyle(RackButtonStyle(compact: true))
                Button("Pan/Tune Reset") {
                    state.resetLinnPansAndExtraTunes()
                }
                .buttonStyle(RackButtonStyle(compact: true))
            }
        }
        .padding(10)
        .background(RackDesign.graphite)
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }

    private var kitMenu: some View {
        Menu {
            Button("Werk-EPROMs (\(state.engineKind.shortTitle))") {
                state.applyLinnKit(nil)
            }
            Button("Percussion-Set (Congas · Cowbell · Cabasa · Tamb)") {
                state.applyLinnPercussionSet()
            }
            Divider()
            Section("Klassiker-Kits") {
                ForEach(LinnDrumCatalog.classicKits) { kit in
                    Button(kit.name) { state.applyLinnKit(kit.index) }
                }
            }
            Divider()
            Section("Genre-Kits") {
                ForEach(LinnDrumCatalog.genreKits) { kit in
                    Button(kit.name) { state.applyLinnKit(kit.index) }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(state.activeLinnKitTitle)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9))
            }
            .frame(width: 170)
        }
        .menuStyle(.borderlessButton)
        .padding(.horizontal, 8)
        .frame(height: 24)
        .background(Color(white: 0.18))
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.black, lineWidth: 1))
    }

    private var voiceList: some View {
        VStack(spacing: 5) {
            HStack(spacing: 8) {
                Text("Pad").frame(width: 68, alignment: .leading)
                Text("Sound-PROM (Chip)").frame(width: 220, alignment: .leading)
                Text("Tuning (-12..+12 st)").frame(width: 195, alignment: .leading)
                Text("Stereo-Pan").frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)

            ForEach(LinnDrumSocket.allCases) { socket in
                voiceRow(socket)
            }
        }
    }

    private func voiceRow(_ socket: LinnDrumSocket) -> some View {
        let installedID = state.linnChipIDs[socket.rawValue]
        let chipTitle = installedID.flatMap(LinnDrumCatalog.chip(id:))?.name
            ?? (LinnDrumCatalog.factoryChip(era: era, socket: socket).map { "\($0.name) (Werk)" } ?? "Werk-EPROM")
        let isCustomChip = installedID != nil

        return VStack(spacing: 4) {
            HStack(spacing: 8) {
                if socket == .hh {
                    HStack(spacing: 3) {
                        Button("CH") { audition(8) }
                            .buttonStyle(RackButtonStyle(compact: true, height: 22))
                            .frame(width: 32)
                        Button("OH") { audition(9) }
                            .buttonStyle(RackButtonStyle(compact: true, height: 22))
                            .frame(width: 32)
                    }
                    .frame(width: 68, alignment: .leading)
                } else {
                    Button(state.channelDisplayLabel(for: socket.instrumentIndex)) {
                        audition(socket.instrumentIndex)
                    }
                    .buttonStyle(RackButtonStyle(selected: isCustomChip, tint: RackDesign.amber, compact: true, height: 22))
                    .frame(width: 68, alignment: .leading)
                    .help("\(socket.fullName) vorhören")
                }

                chipMenu(socket: socket, title: chipTitle, isCustom: isCustomChip)
                    .frame(width: 220, alignment: .leading)

                tuneControl(socket: socket)
                    .frame(width: 195, alignment: .leading)

                panControl(socket: socket)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if socket == .hh {
                HStack(spacing: 8) {
                    Spacer().frame(width: 68)
                    Text("Closed Hi-Hat Decay (VCA)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 220, alignment: .leading)
                    Slider(value: state.controlBinding(\.chDecay), in: 0...1)
                        .frame(width: 135)
                        .accessibilityLabel("Linn Hi-Hat Decay")
                    let ms = 25.0 * (1.0 + 26.0 * Double(state.chDecay) * Double(state.chDecay))
                    Text(String(format: "%.0f ms", ms))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(RackDesign.amber)
                        .frame(width: 52, alignment: .trailing)
                    Spacer()
                }
                .padding(.top, 1)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(socket.rawValue.isMultiple(of: 2) ? RackDesign.darkChassisDeep : RackDesign.graphite.opacity(0.65))
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private func chipMenu(socket: LinnDrumSocket, title: String, isCustom: Bool) -> some View {
        Menu {
            Button {
                state.setLinnChip(nil, socket: socket)
            } label: {
                let factoryName = LinnDrumCatalog.factoryChip(era: era, socket: socket)?.name ?? "Standard"
                Text(state.linnChipIDs[socket.rawValue] == nil ? "✓ Werk: \(factoryName)" : "Werk: \(factoryName)")
            }
            ForEach(LinnChipGroup.allCases) { group in
                let groupChips = LinnDrumCatalog.chips(for: socket, era: era, group: group)
                if !groupChips.isEmpty {
                    Divider()
                    Section(group.title) {
                        ForEach(groupChips) { chip in
                            Button {
                                state.setLinnChip(chip.id, socket: socket)
                            } label: {
                                Text(state.linnChipIDs[socket.rawValue] == chip.id ? "✓ \(chip.name)" : chip.name)
                            }
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 10.5, weight: isCustom ? .bold : .regular, design: .monospaced))
                    .foregroundStyle(isCustom ? RackDesign.amber : Color(white: 0.88))
                    .lineLimit(1)
                Spacer(minLength: 2)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 6)
            .frame(height: 22)
            .background(Color(white: 0.14))
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(isCustom ? RackDesign.amber.opacity(0.6) : Color.black, lineWidth: 0.8))
        }
        .menuStyle(.borderlessButton)
        .accessibilityLabel("\(socket.shortLabel) PROM-Chip")
    }

    private func tuneBinding(for socket: LinnDrumSocket) -> Binding<Float> {
        switch socket {
        case .bd: return state.controlBinding(\.bdtune)
        case .sd: return state.controlBinding(\.sdTune)
        case .lt: return state.controlBinding(\.ltTune)
        case .mt: return state.controlBinding(\.mtTune)
        case .ht: return state.controlBinding(\.htTune)
        case .cr: return state.controlBinding(\.ccTune)
        case .rd: return state.controlBinding(\.rcTune)
        case .rs:
            return Binding(get: { state.linnExtraTunes[0] }, set: { state.linnExtraTunes[0] = max(0, min(1, $0)) })
        case .cp:
            return Binding(get: { state.linnExtraTunes[1] }, set: { state.linnExtraTunes[1] = max(0, min(1, $0)) })
        case .hh:
            return Binding(get: { state.linnExtraTunes[2] }, set: { state.linnExtraTunes[2] = max(0, min(1, $0)) })
        }
    }

    private func tuneControl(socket: LinnDrumSocket) -> some View {
        let binding = tuneBinding(for: socket)
        let semis = (binding.wrappedValue - 0.5) * 24.0
        return HStack(spacing: 4) {
            Slider(value: binding, in: 0...1)
                .frame(width: 120)
                .accessibilityLabel("\(socket.shortLabel) Tuning")
            Text(String(format: "%+.1f st", semis))
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(abs(semis) > 0.05 ? RackDesign.amber : .secondary)
                .frame(width: 50, alignment: .trailing)
            Button("0") { binding.wrappedValue = 0.5 }
                .buttonStyle(RackButtonStyle(compact: true, height: 18))
                .disabled(abs(semis) < 0.05)
                .help("Tuning zurücksetzen (0 st)")
        }
    }

    private func panControl(socket: LinnDrumSocket) -> some View {
        let binding = Binding<Float>(
            get: { state.linnPans[socket.rawValue] },
            set: { state.linnPans[socket.rawValue] = max(0, min(1, $0)) }
        )
        let pct = Int(((binding.wrappedValue - 0.5) * 200).rounded())
        let label = pct == 0 ? "C" : (pct < 0 ? "L\(-pct)" : "R\(pct)")
        return HStack(spacing: 4) {
            Slider(value: binding, in: 0...1)
                .frame(width: 115)
                .accessibilityLabel("\(socket.shortLabel) Pan")
            Text(label)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(pct != 0 ? RackDesign.amber : .secondary)
                .frame(width: 34, alignment: .trailing)
            Button("C") { binding.wrappedValue = 0.5 }
                .buttonStyle(RackButtonStyle(compact: true, height: 18))
                .disabled(pct == 0)
                .help("Pan zentrieren")
        }
    }

    private var footer: some View {
        HStack {
            Text("8-Bit μ-Law EPROM-Synthese · Sample-Clock-Tuning · 2-Pol Analog-Filter · 378 austauschbare PROM-Chips (prozedural erzeugt).")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
        }
    }
}
