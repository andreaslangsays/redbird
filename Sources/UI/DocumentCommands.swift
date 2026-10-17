import SwiftUI
import AppKit
import UniformTypeIdentifiers
import RedbirdCore

@MainActor struct DocumentCommands: Commands {
    @FocusedValue(\.audioTransport) private var engine
    private let units = ["Acid Bass · 1", "Acid Bass · 2", "Drum 1", "Drum 2"]
    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Song öffnen …") { engine?.openSong() }.keyboardShortcut("o").disabled(engine == nil)
        }
        CommandGroup(replacing: .saveItem) {
            Button("Song sichern") { engine?.saveSong(saveAs: false) }.keyboardShortcut("s").disabled(engine == nil)
            Button("Song sichern unter …") { engine?.saveSong(saveAs: true) }.keyboardShortcut("s", modifiers: [.command, .shift]).disabled(engine == nil)
            Divider()
            Menu("Pattern sichern …") { ForEach(0..<4) { i in Button(units[i]) { engine?.savePattern(unit: i) } } }.disabled(engine == nil)
            Menu("Pattern laden …") { ForEach(0..<4) { i in Button(units[i]) { engine?.openPattern(unit: i) } } }.disabled(engine == nil)
        }
    }
}

@MainActor extension AudioEngine {
    private func showDocumentError(_ error: Error) {
        let alert = NSAlert(); alert.messageText = "Datei konnte nicht verarbeitet werden"
        alert.informativeText = error.localizedDescription; alert.runModal()
    }
    func openSong() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = ["redbirdsong", "rb338song", "rbs"].map { UTType(filenameExtension: $0) ?? .data }
        panel.allowsMultipleSelection = false; panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            if url.pathExtension.lowercased() == "rbs" {
                guard let song = RBSParser.parse(data: data, filename: url.lastPathComponent) else { throw RackDocumentError.invalid("Ungültige RBS-Datei.") }
                loadRBSSong(song); documentTitle = url.deletingPathExtension().lastPathComponent; documentURL = nil
            } else {
                try restoreSong(RackDocumentCodec.decodeSong(data)); documentURL = url
            }
        } catch { showDocumentError(error) }
    }
    func saveSong(saveAs: Bool) {
        var url = saveAs ? nil : documentURL
        if url == nil {
            let panel = NSSavePanel(); panel.allowedContentTypes = [UTType(filenameExtension: "redbirdsong") ?? .data]
            panel.nameFieldStringValue = "\(documentTitle).redbirdsong"
            guard panel.runModal() == .OK else { return }; url = panel.url
        }
        guard let url else { return }
        do {
            let title = url.deletingPathExtension().lastPathComponent
            let document = songDocument(title: title); try document.validate()
            try RackDocumentCodec.write(document, to: url); documentURL = url; documentTitle = title
        } catch { showDocumentError(error) }
    }
    func savePattern(unit: Int) {
        let panel = NSSavePanel(); panel.allowedContentTypes = [UTType(filenameExtension: "redbirdpattern") ?? .data]
        panel.nameFieldStringValue = "Pattern-\(unit + 1).redbirdpattern"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { let document = patternDocument(unit: unit); try document.validate(); try RackDocumentCodec.write(document, to: url) }
        catch { showDocumentError(error) }
    }
    func openPattern(unit: Int) {
        let panel = NSOpenPanel(); panel.allowedContentTypes = ["redbirdpattern", "rb338pattern"].map { UTType(filenameExtension: $0) ?? .data }
        panel.allowsMultipleSelection = false; panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try restorePattern(RackDocumentCodec.decodePattern(Data(contentsOf: url)), unit: unit) }
        catch { showDocumentError(error) }
    }
}
