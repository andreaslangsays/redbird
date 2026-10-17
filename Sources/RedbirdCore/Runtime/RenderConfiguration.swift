public struct RenderConfiguration {
    public let sampleRate: Double
    public let maxFrames: Int
    public let minimumBPM: Double
    public let maximumBPM: Double
    public init(sampleRate: Double, maxFrames: Int, minimumBPM: Double = 20, maximumBPM: Double = 240) {
        self.sampleRate = sampleRate; self.maxFrames = maxFrames
        self.minimumBPM = minimumBPM; self.maximumBPM = maximumBPM
    }
    public func validate() throws {
        guard sampleRate.isFinite, (22050...192000).contains(sampleRate), (1...4096).contains(maxFrames),
              minimumBPM.isFinite, maximumBPM.isFinite, minimumBPM >= 20, maximumBPM <= 240, minimumBPM <= maximumBPM else {
            throw RenderPreparationError.invalidConfiguration
        }
    }
}
public enum RenderPreparationError: Error { case invalidConfiguration, atomicsNotLockFree, samplesNotPrepared, engineInitializationFailed }
