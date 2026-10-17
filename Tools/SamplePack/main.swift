import Foundation
import RedbirdCore

do {
    let arguments = Array(CommandLine.arguments.dropFirst())
    guard (2...3).contains(arguments.count) else {
        throw RackDocumentError.invalid("Aufruf: RedbirdSamplePack QUELLE NEUES_ZIEL [AUSWAHL.json]")
    }
    let selection = try arguments.count == 3 ? JSONDecoder().decode(BuiltinModSelection.self, from: Data(contentsOf: URL(fileURLWithPath: arguments[2]))) : nil
    let report = try BuiltinLibraryPackager.pack(source: URL(fileURLWithPath: arguments[0]), destination: URL(fileURLWithPath: arguments[1]), selection: selection)
    print("\(report.presetCount) Sets · \(report.sampleCount) eindeutige Samples · \(report.originalBytes) → \(report.storedBytes) Bytes · verlustfrei geprüft")
} catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
}
