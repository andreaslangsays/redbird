import Foundation
import AVFoundation

/// A borrowed, immutable view. Its owning library must outlive every voice.
public struct PreparedSample {
    public let ptr: UnsafePointer<Float>
    public let count: Int
    public let sourceSampleRate: Double
}

public enum SamplePreparationError: Error, LocalizedError {
    case missing(Int)
    case invalid(Int, String)
    public var errorDescription: String? {
        switch self {
        case .missing(let id): return "Pflichtsample \(id) fehlt. Wiedergabe wurde nicht gestartet."
        case .invalid(let id, let reason): return "Sample \(id) ist ungültig: \(reason)"
        }
    }
}

/// All allocation and decoding happens in prepare, before a render callback exists.
public final class PreparedSampleLibrary {
    private let table: UnsafeMutablePointer<PreparedSample>
    private let allocations: [UnsafeMutablePointer<Float>]
    public let sourceURLs: [Int: URL]
    public var entries: UnsafePointer<PreparedSample> { UnsafePointer(table) }

    fileprivate init(samples: [(UnsafeMutablePointer<Float>, Int, Double)], urls: [Int: URL]) {
        table = .allocate(capacity: 46)
        allocations = samples.map { $0.0 }
        sourceURLs = urls
        for (index, sample) in samples.enumerated() {
            table.advanced(by: index).initialize(to: PreparedSample(ptr: UnsafePointer(sample.0), count: sample.1, sourceSampleRate: sample.2))
        }
    }
    deinit {
        for index in 0..<46 {
            allocations[index].deinitialize(count: table[index].count)
            allocations[index].deallocate()
        }
        table.deinitialize(count: 46)
        table.deallocate()
    }
    @inline(__always) public func getSample(id: Int) -> PreparedSample? {
        guard (1000...1045).contains(id) else { return nil }
        return table[id - 1000]
    }

}

/// Some PCM readers return an aligned prefix before the final partial packet.
public func readSamplePCM(from file: AVAudioFile, frameCount: AVAudioFrameCount) throws -> AVAudioPCMBuffer {
    let format = file.processingFormat
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount),
          let channels = buffer.floatChannelData, !format.isInterleaved else {
        throw RackDocumentError.invalid("Float-PCM-Puffer konnte nicht angelegt werden.")
    }
    try file.read(into: buffer, frameCount: frameCount)
    var read = buffer.frameLength
    if read == frameCount { return buffer }

    guard let tail = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: min(frameCount - read, 4096)),
          let tailChannels = tail.floatChannelData else {
        throw RackDocumentError.invalid("Sample enthält unvollständige PCM-Daten.")
    }
    while read < frameCount {
        try file.read(into: tail, frameCount: min(tail.frameCapacity, frameCount - read))
        guard tail.frameLength > 0 else { throw RackDocumentError.invalid("Sample enthält unvollständige PCM-Daten.") }
        for channel in 0..<Int(format.channelCount) {
            channels[channel].advanced(by: Int(read)).update(from: tailChannels[channel], count: Int(tail.frameLength))
        }
        read += tail.frameLength
    }
    buffer.frameLength = read
    return buffer
}

public func prepareSamples(urls: [Int: URL]) throws -> PreparedSampleLibrary {
    var decoded: [(UnsafeMutablePointer<Float>, Int, Double)] = []
    do {
        for id in 1000...1045 {
            guard let url = urls[id] else { throw SamplePreparationError.missing(id) }
            do {
                let file = try AVAudioFile(forReading: url)
                guard file.length > 0, file.length <= 10_000_000,
                      file.processingFormat.channelCount == 1,
                      file.processingFormat.sampleRate.isFinite, file.processingFormat.sampleRate > 0 else {
                    throw SamplePreparationError.invalid(id, "leeres, zu großes oder nicht monophones Sample")
                }
                let buffer = try readSamplePCM(from: file, frameCount: AVAudioFrameCount(file.length))
                guard let channel = buffer.floatChannelData?[0] else {
                    throw SamplePreparationError.invalid(id, "unvollständige PCM-Daten")
                }
                let count = Int(buffer.frameLength)
                guard UnsafeBufferPointer(start: channel, count: count).allSatisfy({ $0.isFinite }) else {
                    throw SamplePreparationError.invalid(id, "nicht endliche PCM-Werte")
                }
                let p = UnsafeMutablePointer<Float>.allocate(capacity: count)
                p.initialize(from: channel, count: count)
                decoded.append((p, count, file.processingFormat.sampleRate))
            } catch let error as SamplePreparationError { throw error }
            catch { throw SamplePreparationError.invalid(id, error.localizedDescription) }
        }
        return PreparedSampleLibrary(samples: decoded, urls: urls)
    } catch {
        for (p, count, _) in decoded { p.deinitialize(count: count); p.deallocate() }
        throw error
    }
}
