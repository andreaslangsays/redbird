import Foundation

/// German musical-typing layout. Drums deliberately use white-key positions,
/// not MIDI pitches, so hardware pad/GM preferences never transpose them.
public enum ComputerKeyboardLayout {
    private static let whites = Array("asdfghjklöä")
    private static let offsets = [0,2,4,5,7,9,11,12,14,16,17]
    private static let blacks: [Character:Int] = ["w":1,"e":3,"t":6,"z":8,"u":10,"o":13,"p":15]
    private static func character(_ key: String) -> Character? {
        let normalized = key.precomposedStringWithCanonicalMapping.lowercased()
        return normalized.count == 1 ? normalized.first : nil
    }
    public static func semitone(for key: String) -> Int? {
        guard let character = character(key) else { return nil }
        if let index = whites.firstIndex(of: character) { return offsets[index] }
        return blacks[character]
    }
    public static func note(for key: String, octave: Int) -> Int? {
        guard (1...8).contains(octave), let offset = semitone(for:key) else { return nil }
        return (octave+1)*12+offset
    }
    public static func drumInstrument(for key: String) -> Int? {
        guard let c = character(key), let index = whites.firstIndex(of:c) else { return nil }
        return index+1
    }
    public static func octaveShift(for key: String) -> Int? {
        switch character(key) { case "y": return -1; case "x": return 1; default: return nil }
    }
}
