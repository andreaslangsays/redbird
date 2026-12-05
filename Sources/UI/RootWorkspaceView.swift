import AppKit
import RedbirdCore
import SwiftUI

/// Top-level root container hosting both the new flexible DAW **Studio Mode** (default)
/// and the authentic ReBirth-compatible **Classic Mode** (`MainRackView`).
@MainActor public struct RootWorkspaceView: View {
    @AppStorage("redbirdWorkspaceMode") private var storedMode: String = WorkspaceMode.studio.rawValue
    @StateObject private var studioEngine = StudioAudioEngine(startDevice: false)
    @State private var hasRestoredStudio = false

    public init() {}

    private var modeBinding: Binding<WorkspaceMode> {
        Binding(
            get: { WorkspaceMode(rawValue: storedMode) ?? .studio },
            set: { newMode in
                storedMode = newMode.rawValue
            }
        )
    }

    private var activeMode: WorkspaceMode {
        WorkspaceMode(rawValue: storedMode) ?? .studio
    }

    public var body: some View {
        Group {
            if activeMode == .studio {
                StudioWorkspaceView(engine: studioEngine, workspaceMode: modeBinding)
                    .onAppear {
                        if !hasRestoredStudio {
                            hasRestoredStudio = true
                            studioEngine.restoreAutoSaveIfAvailable()
                        }
                        studioEngine.startAudioEngine()
                    }
                    .onDisappear {
                        studioEngine.autoSave()
                        studioEngine.stopAudioEngine()
                    }
            } else {
                VStack(spacing: 0) {
                    classicModeBanner
                    MainRackView()
                }
                .onAppear {
                    studioEngine.stopAudioEngine()
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            if activeMode == .studio { studioEngine.autoSave() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            if activeMode == .studio { studioEngine.autoSave() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .redbirdSwitchWorkspaceMode)) { note in
            if let raw = note.object as? String, let mode = WorkspaceMode(rawValue: raw) {
                storedMode = mode.rawValue
            }
        }
    }

    private var classicModeBanner: some View {
        HStack(spacing: 10) {
            HStack(spacing: 5) {
                Circle().fill(StudioPalette.accentAmber).frame(width: 7, height: 7)
                Text("CLASSIC MODE · ReBirth 338 Rack")
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(StudioPalette.textSecondary)
            }
            Spacer()
            Button {
                storedMode = WorkspaceMode.studio.rawValue
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "rectangle.3.group")
                    Text("Zurück zum Studio Mode")
                }
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(Color.black)
                .padding(.horizontal, 10)
                .frame(height: 22)
                .background(StudioPalette.accentAmber)
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .frame(height: 30)
        .background(StudioPalette.bgHeader)
        .overlay(alignment: .bottom) {
            Rectangle().fill(StudioPalette.borderStrong).frame(height: 1)
        }
    }
}

public extension Notification.Name {
    static let redbirdSwitchWorkspaceMode = Notification.Name("RedbirdSwitchWorkspaceMode")
}
