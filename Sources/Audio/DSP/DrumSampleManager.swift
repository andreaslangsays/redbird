import Foundation

/// App-bundle resource discovery only. Core playback always receives prepared data.
public enum DrumSampleManager {
    public static func bundledURLs() -> [Int: URL] {
        var urls: [Int: URL] = [:]
        for id in 1000...1045 {
            if let url = Bundle.module.url(forResource: String(id), withExtension: nil, subdirectory: "Assets/Audio") { urls[id] = url }
        }
        return urls
    }
}
