import AVFoundation
import Foundation
import RedbirdCore

@MainActor extension AudioEngine {
    func exportAudio(to destination: URL, patternBars: Int, tailSeconds: Double) async throws {
        guard audioUnitHost == nil, preparationError == nil, let sampleLibrary,
              (1...256).contains(patternBars), tailSeconds.isFinite, (0...15).contains(tailSeconds) else {
            throw RackDocumentError.invalid("Audio-Export ist mit diesen Einstellungen nicht verfügbar.")
        }

        var document = songDocument(title: documentTitle)
        let isSong = document.arrangement?.mode == .song
        let beats = isSong ? document.arrangement?.durationBeats ?? 0 : Double(patternBars * 4)
        guard beats > 0 else { throw RackDocumentError.invalid("Das Song-Arrangement ist leer.") }
        document.arrangement?.loop = false

        let offline = AudioEngine(startDevice: false, startPolling: false,
                                  backend: soundEngineBackend, preparedSamples: sampleLibrary)
        if let error = offline.preparationError { throw RackDocumentError.invalid(error) }
        try offline.restoreSong(document, preservingSampleLibrary: true)
        if var profile = appliedSettings {
            // The current document already holds the audible control values.
            profile.bassRanges = SettingsProfile().bassRanges
            profile.engineTrims = engineTrimsSubject.value
            offline.applySettings(profile)
        } else {
            for kind in SynthEngineKind.allCases { offline.setEngineTrim(kind, db: engineTrim(kind)) }
        }
        offline.controller.setSoloMask(soloState.mask)
        offline.startPlayback()
        offline.settleOfflineControls()

        let rate = offline.outputSampleRate
        let musicFrames = Int((beats * 60 / offline.clock.bpm * rate).rounded())
        let totalFrames = musicFrames + (isSong ? Int((tailSeconds * rate).rounded()) : 0)
        // Standard RIFF/WAVE has a 32-bit data size.
        guard totalFrames < (Int(UInt32.max) - 4096) / 6 else {
            throw RackDocumentError.invalid("Der Export überschreitet die maximale Größe einer WAV-Datei.")
        }
        let staging = destination.deletingLastPathComponent().appendingPathComponent(".redbird-\(UUID()).wav")
        defer { try? FileManager.default.removeItem(at: staging) }
        do {
            let file = try AVAudioFile(forWriting: staging, settings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: rate,
                AVNumberOfChannelsKey: 2,
                AVLinearPCMBitDepthKey: 24
            ], commonFormat: .pcmFormatFloat32, interleaved: false)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 1024),
                  let channels = buffer.floatChannelData else {
                throw RackDocumentError.invalid("Der WAV-Puffer konnte nicht angelegt werden.")
            }

            var written = 0
            while written < totalFrames {
                try Task.checkCancellation()
                let count = min(1024, totalFrames - written)
                buffer.frameLength = AVAudioFrameCount(count)
                offline.renderOffline(frameCount: count, left: channels[0], right: channels[1])
                try file.write(from: buffer)
                written += count
                if written.isMultiple(of: 8192) { try await Task.sleep(for: .milliseconds(1)) }
            }
            if #available(macOS 15, *) { file.close() }
        }
        try Task.checkCancellation()
        let manager = FileManager.default
        if manager.fileExists(atPath: destination.path) {
            _ = try manager.replaceItemAt(destination, withItemAt: staging)
        } else {
            try manager.moveItem(at: staging, to: destination)
        }
    }
}
