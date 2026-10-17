import SwiftUI
import Combine
import RedbirdCore

struct RackControlDescriptor<State: ObservableObject>: Identifiable {
    let title: String
    let id: ParameterID
    let path: ReferenceWritableKeyPath<State, Float>
    let publisher: KeyPath<State, Published<Float>.Publisher>
    let defaultValue: Float

    init(_ title: String, _ id: ParameterID, _ path: ReferenceWritableKeyPath<State, Float>, _ publisher: KeyPath<State, Published<Float>.Publisher>, _ defaultValue: Float = 0.5) {
        self.title = title
        self.id = id
        self.path = path
        self.publisher = publisher
        self.defaultValue = defaultValue
    }
}

struct RackDrumChannel<State: ObservableObject>: Identifiable {
    let id: Int
    let title: String
    let controls: [RackControlDescriptor<State>]
}

enum RackDrumCatalog {
    static let channels808: [RackDrumChannel<TR808State>] = [
        .init(id: 0, title: "AC", controls: [.init("ACC", .d8AccentLevel, \.accentLevel, \.$accentLevel, 0.58)]),
        .init(id: 1, title: "BD", controls: [.init("TONE", .d8BdTone, \.bdTone, \.$bdTone, 0.88), .init("DEC", .d8BdDecay, \.bdDecay, \.$bdDecay, 0.55), .init("LEVEL", .d8BdLevel, \.bdLevel, \.$bdLevel, 0.85)]),
        .init(id: 2, title: "SD", controls: [.init("TUNE", .d8SdTune, \.sdTune, \.$sdTune, 0.74), .init("SNAP", .d8SdSnappy, \.sdSnappy, \.$sdSnappy, 0.55), .init("LEVEL", .d8SdLevel, \.sdLevel, \.$sdLevel, 0.8)]),
        .init(id: 3, title: "LT", controls: [.init("TUNE", .d8LtTune, \.ltTune, \.$ltTune, 0.75), .init("LEVEL", .d8LtLevel, \.ltLevel, \.$ltLevel, 0.7)]),
        .init(id: 4, title: "MT", controls: [.init("TUNE", .d8MtTune, \.mtTune, \.$mtTune, 0.75), .init("LEVEL", .d8MtLevel, \.mtLevel, \.$mtLevel, 0.7)]),
        .init(id: 5, title: "HT", controls: [.init("TUNE", .d8HtTune, \.htTune, \.$htTune, 0.75), .init("LEVEL", .d8HtLevel, \.htLevel, \.$htLevel, 0.7)]),
        .init(id: 6, title: "RS", controls: [.init("LEVEL", .d8RsLevel, \.rsLevel, \.$rsLevel, 0.75)]),
        .init(id: 7, title: "CP", controls: [.init("LEVEL", .d8CpLevel, \.cpLevel, \.$cpLevel, 0.75)]),
        .init(id: 8, title: "CB", controls: [.init("LEVEL", .d8CbLevel, \.cbLevel, \.$cbLevel, 0.7)]),
        .init(id: 9, title: "CY", controls: [.init("TONE", .d8CyTone, \.cyTone, \.$cyTone, 0.7), .init("DEC", .d8CyDecay, \.cyDecay, \.$cyDecay, 0.55), .init("LEVEL", .d8CyLevel, \.cyLevel, \.$cyLevel, 0.7)]),
        .init(id: 10, title: "OH", controls: [.init("DEC", .d8OhDecay, \.ohDecay, \.$ohDecay, 0.65), .init("LEVEL", .d8OhLevel, \.ohLevel, \.$ohLevel, 0.75)]),
        .init(id: 11, title: "CH", controls: [.init("LEVEL", .d8ChLevel, \.chLevel, \.$chLevel, 0.75)])
    ]

    static let channels909: [RackDrumChannel<TR909State>] = [
        .init(id: 0, title: "AC", controls: [.init("ACC", .d9AccentLevel, \.accentLevel, \.$accentLevel, 0.58), .init("FLAM", .d9FlamTime, \.flamTime, \.$flamTime, 0.4)]),
        .init(id: 1, title: "BD", controls: [.init("TUNE", .d9Bdtune, \.bdtune, \.$bdtune), .init("ATK", .d9BdAttack, \.bdAttack, \.$bdAttack, 0.65), .init("DEC", .d9BdDecay, \.bdDecay, \.$bdDecay, 0.55), .init("LEVEL", .d9BdLevel, \.bdLevel, \.$bdLevel, 0.85)]),
        .init(id: 2, title: "SD", controls: [.init("TUNE", .d9SdTune, \.sdTune, \.$sdTune), .init("TONE", .d9SdTone, \.sdTone, \.$sdTone, 0.55), .init("SNAP", .d9SdSnappy, \.sdSnappy, \.$sdSnappy, 0.65), .init("LEVEL", .d9SdLevel, \.sdLevel, \.$sdLevel, 0.8)]),
        .init(id: 3, title: "LT", controls: [.init("TUNE", .d9LtTune, \.ltTune, \.$ltTune), .init("DEC", .d9LtDecay, \.ltDecay, \.$ltDecay), .init("LEVEL", .d9LtLevel, \.ltLevel, \.$ltLevel, 0.7)]),
        .init(id: 4, title: "MT", controls: [.init("TUNE", .d9MtTune, \.mtTune, \.$mtTune), .init("DEC", .d9MtDecay, \.mtDecay, \.$mtDecay), .init("LEVEL", .d9MtLevel, \.mtLevel, \.$mtLevel, 0.7)]),
        .init(id: 5, title: "HT", controls: [.init("TUNE", .d9HtTune, \.htTune, \.$htTune), .init("DEC", .d9HtDecay, \.htDecay, \.$htDecay), .init("LEVEL", .d9HtLevel, \.htLevel, \.$htLevel, 0.7)]),
        .init(id: 6, title: "RS", controls: [.init("LEVEL", .d9RsLevel, \.rsLevel, \.$rsLevel, 0.75)]),
        .init(id: 7, title: "CP", controls: [.init("LEVEL", .d9CpLevel, \.cpLevel, \.$cpLevel, 0.75)]),
        .init(id: 8, title: "CH", controls: [.init("DEC", .d9ChDecay, \.chDecay, \.$chDecay), .init("LEVEL", .d9HhLevel, \.hhLevel, \.$hhLevel, 0.75)]),
        .init(id: 9, title: "OH", controls: [.init("DEC", .d9OhDecay, \.ohDecay, \.$ohDecay, 0.65)]),
        .init(id: 10, title: "CR", controls: [.init("TUNE", .d9CcTune, \.ccTune, \.$ccTune), .init("LEVEL", .d9CcLevel, \.ccLevel, \.$ccLevel, 0.75)]),
        .init(id: 11, title: "RD", controls: [.init("TUNE", .d9RcTune, \.rcTune, \.$rcTune), .init("LEVEL", .d9RcLevel, \.rcLevel, \.$rcLevel, 0.75)])
    ]
}
