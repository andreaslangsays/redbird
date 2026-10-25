import RedbirdCore

extension AudioEngine {
    /// Decode before changing playback; bundled templates always become a new document.
    func loadFactorySong(_ preset: FactorySongPreset) throws {
        let contents = try preset.load()
        if case let .native(document) = contents {
            try restoreSong(document)
            documentURL = nil
            return
        }
        guard case let .legacy(song) = contents else { return }
        try restoreBuiltinKits([nil, nil])
        stopPlayback()
        // These legacy templates have no swing or per-unit compressor routing fields.
        // Reset modern state that otherwise could leak from the preceding song.
        clock.shuffle = 0
        synth1State.compOn = false; synth2State.compOn = false
        tr808State.compOn = false; tr909State.compOn = false
        loadRBSSong(song)
    }
}
