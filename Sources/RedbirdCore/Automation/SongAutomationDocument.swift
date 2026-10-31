import Foundation

public enum AutomationOwner: Int, Codable, CaseIterable, Sendable {
    case synthOne = 0, synthTwo = 1, tr808 = 2, tr909 = 3, fxMaster = 4
}

public struct SongAutomationPoint: Codable, Equatable, Sendable {
    public var beat: Double
    public var value: Float
    public init(beat: Double = 0, value: Float = 0) { self.beat = beat; self.value = value }
}

public struct SongAutomationLane: Codable, Equatable, Sendable {
    public var address: UInt32
    public var baseValue: Float
    public var points: [SongAutomationPoint]
    public init(address: UInt32 = 0, baseValue: Float = 0, points: [SongAutomationPoint] = []) {
        self.address = address; self.baseValue = baseValue; self.points = points
    }
}

public struct SongAutomationTrack: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var lanes: [SongAutomationLane]
    public init(enabled: Bool = false, lanes: [SongAutomationLane] = []) { self.enabled = enabled; self.lanes = lanes }
}

public struct SongAutomationDocument: Codable, Equatable, Sendable {
    public static let maximumPoints = 262_144
    public static let maxBeat: Double = 65_536
    /// Fixed owner order: Synth 1, Synth 2, TR-808, TR-909, FX/Master.
    public var tracks: [SongAutomationTrack]
    public init(tracks: [SongAutomationTrack] = Array(repeating: SongAutomationTrack(), count: 5)) { self.tracks = tracks }
    public var totalPointCount: Int { tracks.reduce(0) { $0 + $1.lanes.reduce(0) { $0 + $1.points.count } } }
    public var isValid: Bool { (try? validate()) != nil }

    public func validate() throws {
        guard tracks.count == AutomationOwner.allCases.count else { throw invalid("Automation benötigt fünf Spuren.") }
        var count = 0
        for owner in AutomationOwner.allCases {
            var addresses = Set<UInt32>()
            for lane in tracks[owner.rawValue].lanes {
                guard addresses.insert(lane.address).inserted,
                      let parameter = ParameterID.automationParameter(address: lane.address), parameter.automationOwner == owner,
                      parameter.automationValidated(lane.baseValue) == lane.baseValue else { throw invalid("Ungültige Automationsspur oder Basiswert.") }
                var previous: Double = -1
                for point in lane.points {
                    guard Self.validBeat(point.beat), point.beat > previous,
                          parameter.automationValidated(point.value) == point.value else { throw invalid("Ungültiger Automationspunkt.") }
                    previous = point.beat
                }
                count += lane.points.count
                guard count <= Self.maximumPoints else { throw invalid("Zu viele Automationspunkte.") }
            }
        }
    }

    /// Latch-replaces only each touched lane's interval, preserving its original baseline and later sound.
    /// Capture duplicates at one beat resolve in input order; the last applied event wins.
    public func replacing(owner: AutomationOwner, captured: [SongAutomationLane], endBeat: Double) throws -> SongAutomationDocument {
        try validate()
        guard Self.validBeat(endBeat) else { throw invalid("Ungültiges Ende der Automation.") }
        var result = self
        var addresses = Set<UInt32>()
        for capture in captured {
            guard addresses.insert(capture.address).inserted, !capture.points.isEmpty,
                  let parameter = ParameterID.automationParameter(address: capture.address), parameter.automationOwner == owner,
                  parameter.automationValidated(capture.baseValue) == capture.baseValue else { throw invalid("Ungültige aufgenommene Automationsspur.") }
            var byBeat: [Double: Float] = [:]
            for point in capture.points {
                guard Self.validBeat(point.beat), point.beat <= endBeat,
                      parameter.automationValidated(point.value) == point.value else { throw invalid("Ungültiger aufgenommener Automationspunkt.") }
                byBeat[point.beat] = point.value
            }
            let points = byBeat.keys.sorted().map { SongAutomationPoint(beat: $0, value: byBeat[$0]!) }
            let startBeat = points[0].beat
            if let index = result.tracks[owner.rawValue].lanes.firstIndex(where: { $0.address == capture.address }) {
                let old = result.tracks[owner.rawValue].lanes[index]
                var merged = old.points.filter { $0.beat < startBeat }
                merged.append(contentsOf: points)
                // Restore the previous read at the exclusive end when an old later region exists.
                if byBeat[endBeat] == nil, old.points.contains(where: { $0.beat >= endBeat }) {
                    let chased = old.points.last(where: { $0.beat <= endBeat })?.value ?? old.baseValue
                    merged.append(SongAutomationPoint(beat: endBeat, value: chased))
                }
                merged.append(contentsOf: old.points.filter { $0.beat > endBeat })
                result.tracks[owner.rawValue].lanes[index].points = merged
            } else {
                result.tracks[owner.rawValue].lanes.append(SongAutomationLane(address: capture.address, baseValue: capture.baseValue, points: points))
            }
        }
        try result.validate()
        return result
    }

    private static func validBeat(_ value: Double) -> Bool { value.isFinite && (0...maxBeat).contains(value) }
    private func invalid(_ reason: String) -> RackDocumentError { .invalid(reason) }
}
