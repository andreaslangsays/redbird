import SwiftUI
import AppKit
import UniformTypeIdentifiers
import RedbirdCore

@MainActor struct DocumentCommands: Commands {
    @FocusedValue(\.audioTransport) private var engine
    @ObservedObject private var recentStore = RecentFilesStore.shared
    private let units = ["Acid Bass · 1", "Acid Bass · 2", "Drum 1", "Drum 2"]
    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Neuer Song") { engine?.newSong() }.keyboardShortcut("n").disabled(engine == nil)
            Button("Song öffnen …") { engine?.openSong() }.keyboardShortcut("o").disabled(engine == nil)
            Menu("Zuletzt geöffnet") {
                if recentStore.items.isEmpty {
                    Text("Keine Einträge").disabled(true)
                } else {
                    ForEach(recentStore.items) { item in
                        Button(item.displayTitle) {
                            engine?.openRecent(item)
                        }
                    }
                    Divider()
                    Button("Einträge löschen") {
                        recentStore.clearRecents()
                    }
                }
            }
        }
        CommandGroup(replacing: .saveItem) {
            Button("Song sichern") { engine?.saveSong(saveAs: false) }.keyboardShortcut("s").disabled(engine == nil)
            Button("Song sichern unter …") { engine?.saveSong(saveAs: true) }.keyboardShortcut("s", modifiers: [.command, .shift]).disabled(engine == nil)
            Divider()
            Button("Audio exportieren …") { engine?.showsAudioExport = true }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(engine == nil || engine?.audioUnitHost != nil)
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
    
    @discardableResult
    func openSongFile(from url: URL) -> Bool {
        do {
            let data = try Data(contentsOf: url)
            if url.pathExtension.lowercased() == "rbs" {
                guard let song = RBSParser.parse(data: data, filename: url.lastPathComponent) else {
                    throw RackDocumentError.invalid("Ungültige RBS-Datei.")
                }
                loadRBSSong(song)
                documentTitle = url.deletingPathExtension().lastPathComponent
                documentURL = url
                RecentFilesStore.shared.addRecent(url: url, name: documentTitle, kind: .rbs)
                RecentFilesStore.shared.lastProjectURL = url
                return true
            } else {
                let doc = try RackDocumentCodec.decodeSong(data)
                try restoreSong(doc)
                documentURL = url
                RecentFilesStore.shared.addRecent(url: url, name: documentTitle, kind: .song)
                RecentFilesStore.shared.lastProjectURL = url
                return true
            }
        } catch {
            showDocumentError(error)
            return false
        }
    }
    
    func openSong() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = ["redbirdsong", "rb338song", "redbirdweb", "rbs", "json"].map { UTType(filenameExtension: $0) ?? .data }
        panel.allowsMultipleSelection = false; panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openSongFile(from: url)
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
            try RackDocumentCodec.write(document, to: url)
            documentURL = url
            documentTitle = title
            RecentFilesStore.shared.addRecent(url: url, name: title, kind: .song)
            RecentFilesStore.shared.lastProjectURL = url
        } catch { showDocumentError(error) }
    }
    
    func savePattern(unit: Int) {
        let panel = NSSavePanel(); panel.allowedContentTypes = [UTType(filenameExtension: "redbirdpattern") ?? .data]
        panel.nameFieldStringValue = "Pattern-\(unit + 1).redbirdpattern"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let document = patternDocument(unit: unit); try document.validate()
            try RackDocumentCodec.write(document, to: url)
            let name = url.deletingPathExtension().lastPathComponent
            RecentFilesStore.shared.addRecent(url: url, name: name, kind: .pattern, unit: unit)
        }
        catch { showDocumentError(error) }
    }
    
    @discardableResult
    func openPatternFile(from url: URL, unit: Int? = nil) -> Bool {
        do {
            let data = try Data(contentsOf: url)
            let doc = try RackDocumentCodec.decodePattern(data)
            let targetUnit: Int
            if let unit {
                targetUnit = unit
            } else {
                if doc.bass != nil { targetUnit = 0 }
                else if doc.drum808 != nil { targetUnit = 2 }
                else if doc.drum909 != nil { targetUnit = 3 }
                else { targetUnit = 0 }
            }
            try restorePattern(doc, unit: targetUnit)
            let name = url.deletingPathExtension().lastPathComponent
            RecentFilesStore.shared.addRecent(url: url, name: name, kind: .pattern, unit: targetUnit)
            return true
        } catch {
            showDocumentError(error)
            return false
        }
    }
    
    func openPattern(unit: Int) {
        let panel = NSOpenPanel(); panel.allowedContentTypes = ["redbirdpattern", "rb338pattern"].map { UTType(filenameExtension: $0) ?? .data }
        panel.allowsMultipleSelection = false; panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openPatternFile(from: url, unit: unit)
    }
    
    func openRecent(_ item: RecentItem) {
        switch item.kind {
        case .song, .rbs:
            guard let url = item.url else { return }
            openSongFile(from: url)
        case .pattern:
            guard let url = item.url else { return }
            openPatternFile(from: url, unit: item.unit)
        case .factorySong:
            if let preset = FactorySongPreset.allCases.first(where: { $0.title == item.name }) {
                openFactorySong(preset)
            }
        }
    }
    
    func newSong() {
        stopPlayback()
        rewind()
        try? automationState.session.load(nil)
        automationState.synchronize()
        songState.load(SongArrangement())
        soloState.reset()
        documentURL = nil
        documentTitle = "Unbenannt"
        synth1State.patterns = (0..<32).map { _ in TB303Pattern() }
        synth2State.patterns = (0..<32).map { _ in TB303Pattern() }
        tr808State.patterns = (0..<32).map { _ in TR808Pattern() }
        tr909State.patterns = (0..<32).map { _ in TR909Pattern() }
        synth1State.selectedBank = 0; synth1State.selectedPatternInBank = 0
        synth2State.selectedBank = 0; synth2State.selectedPatternInBank = 0
        tr808State.selectedBank = 0; tr808State.selectedPatternInBank = 0
        tr909State.selectedBank = 0; tr909State.selectedPatternInBank = 0
        clock.bpm = 120.0
        clock.shuffle = 0.0
        publishPatterns()
        autoSaveCurrentSession()
    }
    
    func restoreLastProjectIfAvailable() {
        guard audioUnitHost == nil else { return }
        
        // 1. Try autosaved session if available - ALWAYS restore the exact state the user left off with!
        let autoSaveURL = RecentFilesStore.shared.autoSaveSessionURL
        if FileManager.default.fileExists(atPath: autoSaveURL.path) {
            do {
                let data = try Data(contentsOf: autoSaveURL)
                let doc = try RackDocumentCodec.decodeSong(data)
                try restoreSong(doc)
                documentTitle = doc.title
                if let lastURL = RecentFilesStore.shared.lastProjectURL, FileManager.default.fileExists(atPath: lastURL.path) {
                    documentURL = lastURL
                }
                return
            } catch {
                print("Autosave restore failed: \(error)")
                // fall through to backup options if autosave file is corrupted
            }
        }
        
        // 2. If the last opened project was a factory song preset
        if RecentFilesStore.shared.lastProjectKind == .factorySong,
           let name = RecentFilesStore.shared.lastProjectName,
           let preset = FactorySongPreset.allCases.first(where: { $0.title == name }) {
            do {
                try loadFactorySong(preset)
                return
            } catch {
                // fall through
            }
        }
        
        // 3. Try explicit lastProjectURL
        if let lastURL = RecentFilesStore.shared.lastProjectURL,
           FileManager.default.fileExists(atPath: lastURL.path) {
            do {
                let data = try Data(contentsOf: lastURL)
                if lastURL.pathExtension.lowercased() == "rbs" {
                    if let song = RBSParser.parse(data: data, filename: lastURL.lastPathComponent) {
                        loadRBSSong(song)
                        documentTitle = lastURL.deletingPathExtension().lastPathComponent
                        documentURL = lastURL
                        return
                    }
                } else {
                    let doc = try RackDocumentCodec.decodeSong(data)
                    try restoreSong(doc)
                    documentURL = lastURL
                    documentTitle = lastURL.deletingPathExtension().lastPathComponent
                    return
                }
            } catch {
                // fall through to next options
            }
        }
        
        // 4. Try most recent song/rbs or factorySong in recents list that exists on disk
        for item in RecentFilesStore.shared.items {
            if let url = item.url, FileManager.default.fileExists(atPath: url.path) {
                if item.kind == .song || item.kind == .rbs {
                    do {
                        let data = try Data(contentsOf: url)
                        if url.pathExtension.lowercased() == "rbs" {
                            if let song = RBSParser.parse(data: data, filename: url.lastPathComponent) {
                                loadRBSSong(song)
                                documentTitle = url.deletingPathExtension().lastPathComponent
                                documentURL = url
                                return
                            }
                        } else {
                            let doc = try RackDocumentCodec.decodeSong(data)
                            try restoreSong(doc)
                            documentURL = url
                            documentTitle = url.deletingPathExtension().lastPathComponent
                            return
                        }
                    } catch {
                        continue
                    }
                }
            } else if item.kind == .factorySong {
                if let preset = FactorySongPreset.allCases.first(where: { $0.title == item.name }) {
                    if (try? loadFactorySong(preset)) != nil {
                        return
                    }
                }
            }
        }
    }
    
    func autoSaveCurrentSession() {
        guard audioUnitHost == nil else { return }
        let autoSaveURL = RecentFilesStore.shared.autoSaveSessionURL
        do {
            let doc = songDocument(title: documentTitle)
            try doc.validate()
            try RackDocumentCodec.write(doc, to: autoSaveURL)
            if let url = documentURL {
                RecentFilesStore.shared.lastProjectURL = url
                RecentFilesStore.shared.lastProjectName = documentTitle
                RecentFilesStore.shared.lastProjectKind = url.pathExtension.lowercased() == "rbs" ? .rbs : .song
            }
        } catch {
            print("AutoSave error: \(error)")
        }
    }
}
