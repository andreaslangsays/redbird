import AVFoundation
import Foundation
import RedbirdCore

struct DrumSampleEdit: Sendable {
    var source: URL
    var levelDB: Double = 0
    var highPassHz: Double = 0
    var lowPassHz: Double = 0

    func bakedAudio() throws -> Data {
        let file = try AVAudioFile(forReading: source, commonFormat: .pcmFormatFloat32, interleaved: false)
        let format = file.processingFormat
        guard (1...2).contains(format.channelCount), (1...2_000_000).contains(file.length),
              format.sampleRate.isFinite, format.sampleRate > 0,
              let mono = AVAudioFormat(standardFormatWithSampleRate: format.sampleRate, channels: 1) else {
            throw RackDocumentError.invalid("Bitte ein kurzes Mono- oder Stereo-Sample importieren.")
        }
        let input = try readSamplePCM(from: file, frameCount: AVAudioFrameCount(file.length))
        guard let channels = input.floatChannelData,
              let output = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: input.frameLength),
              let result = output.floatChannelData?[0] else {
            throw RackDocumentError.invalid("Sample enthält unvollständige PCM-Daten.")
        }
        output.frameLength = input.frameLength
        let rate = format.sampleRate
        func coefficient(_ hz: Double) -> Float { Float(1 - exp(-2 * Double.pi * min(hz, rate * 0.45) / rate)) }
        let high = coefficient(highPassHz), low = coefficient(lowPassHz)
        let gain = Float(pow(10, levelDB / 20))
        var highMemory: Float = 0
        var lowMemory: Float = 0
        for index in 0..<Int(input.frameLength) {
            var value = channels[0][index]
            if format.channelCount == 2 { value = 0.5 * value + 0.5 * channels[1][index] }
            if high > 0 {
                highMemory += high * (value - highMemory)
                value -= highMemory
            }
            if low > 0 {
                lowMemory += low * (value - lowMemory)
                value = lowMemory
            }
            let sample = value * gain
            guard sample.isFinite else { throw RackDocumentError.invalid("Sample enthält ungültige PCM-Werte.") }
            result[index] = sample
        }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).caf")
        defer { try? FileManager.default.removeItem(at: url) }
        try autoreleasepool {
            let writer = try AVAudioFile(forWriting: url, settings: mono.settings,
                                         commonFormat: .pcmFormatFloat32, interleaved: false)
            try writer.write(from: output)
            if #available(macOS 15, *) { writer.close() }
        }
        return try Data(contentsOf: url)
    }
}

@MainActor extension AudioEngine {
    @discardableResult func loadUserDrumKit(from url: URL) async throws -> DrumKitManifest {
        guard audioUnitHost == nil, soundEngineBackend == .cxxDirect, !isLoadingBuiltinMod else {
            throw RackDocumentError.invalid("Ein eigenes Drumkit kann gerade nicht geladen werden.")
        }
        isLoadingBuiltinMod = true
        defer { isLoadingBuiltinMod = false }
        let current = presetSampleURLs
        let factory = DrumSampleManager.bundledURLs()
        let manager = FileManager.default
        let prepared = try await Task.detached(priority: .userInitiated) {
            let (kit, edits) = try UserDrumKits.read(from: url)
            let destination = try UserDrumKits.packageURL(for: kit.metadata.id)
            var sources = factory.merging(current) { _, current in current }
            for id in kit.family.sampleIDs { sources[id] = edits[id] ?? factory[id] }
            let samples = try prepareSamples(urls: sources)
            if destination.resolvingSymlinksInPath() == url.resolvingSymlinksInPath() { return (kit, samples) }

            if manager.fileExists(atPath: destination.path) {
                let (installed, _) = try UserDrumKits.read(from: destination)
                guard installed == kit else { throw RackDocumentError.invalid("Diese Kit-ID ist bereits mit anderen Samples belegt.") }
            } else {
                let root = url.resolvingSymlinksInPath()
                let data = try Dictionary(uniqueKeysWithValues: kit.assets.map { asset in
                    (asset.id, try Data(contentsOf: root.appendingPathComponent(asset.path), options: .mappedIfSafe))
                })
                try manager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try PresetPackage.write(.kit(kit), assets: data, to: destination)
            }
            let installed = try UserDrumKits.sampleURLs(for: kit.metadata.id, family: kit.family, fallback: factory)
            for id in kit.family.sampleIDs { sources[id] = installed[id] }
            return (kit, try prepareSamples(urls: sources))
        }.value
        try replacePreparedSamples(prepared.1, unit: prepared.0.family == .tr808 ? 2 : 3)
        loadedModIDs[prepared.0.family == .tr808 ? 0 : 1] = UserDrumKits.identifier(for: prepared.0.metadata.id)
        return prepared.0
    }
}
