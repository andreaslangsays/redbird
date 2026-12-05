import SwiftUI
import AppKit
import RedbirdCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        
        if let window = NSApp.windows.first {
            window.title = "Redbird - Untitled song"
            window.styleMask.insert([.resizable, .miniaturizable, .closable, .titled])
            window.collectionBehavior.insert([.fullScreenPrimary, .fullScreenAllowsTiling])
        }
    }
    
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        BuiltinSampleArchive.removeSessionCache()
    }
}

public struct RedbirdApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    /// Executes headless CLI verification flags before SwiftUI/AppKit initializes WindowServer.
    public static func handleCLIFlagsIfNeeded() {
        if CommandLine.arguments.contains("--verify-builtin-kits") {
            do {
                let fallback = DrumSampleManager.bundledURLs()
                _ = try prepareSamples(urls: fallback)
                for preset in BuiltinModCatalog.presets {
                    try autoreleasepool { _ = try prepareSamples(urls: preset.sampleURLs(fallback: fallback)) }
                }
                print("Original-Drums und \(BuiltinModCatalog.presets.count) Klangsets aus dem App-Paket erfolgreich geladen.")
                BuiltinSampleArchive.removeSessionCache()
                exit(0)
            } catch {
                BuiltinSampleArchive.removeSessionCache()
                FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
                exit(1)
            }
        }
        if CommandLine.arguments.contains("--test") {
            testParserAndAudio()
            exit(0)
        }
    }
    
    public init() {
        Self.handleCLIFlagsIfNeeded()
        AppPreferenceMigration.migrateLegacyDomain()
    }
    
    public var body: some Scene {
        WindowGroup {
            RootWorkspaceView()
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            DocumentCommands()
            PresetCommands()
            TransportCommands()
            CommandMenu("Darstellung") {
                Button("Studio Mode (DAW)") {
                    NotificationCenter.default.post(name: .redbirdSwitchWorkspaceMode, object: WorkspaceMode.studio.rawValue)
                }
                .keyboardShortcut("1", modifiers: [.command])
                Button("Classic Mode (ReBirth Rack)") {
                    NotificationCenter.default.post(name: .redbirdSwitchWorkspaceMode, object: WorkspaceMode.classic.rawValue)
                }
                .keyboardShortcut("2", modifiers: [.command])
                Divider()
                Button("Vollbild umschalten") {
                    NSApp.keyWindow?.toggleFullScreen(nil)
                }
                .keyboardShortcut("f", modifiers: [.control, .command])
            }
        }
        Settings { SettingsView(store: .shared).frame(width: 900, height: 580) }
    }
}
