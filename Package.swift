// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Redbird",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "Redbird", targets: ["RedbirdHost"]),
        .executable(name: "RedbirdAU", targets: ["RedbirdAUExtension"])
    ],
    targets: [
        .executableTarget(name: "RedbirdAUProbe", dependencies: ["RedbirdCore"], path: "Tools/AudioUnitHostProbe"),
        .executableTarget(name: "RedbirdSamplePack", dependencies: ["RedbirdCore"], path: "Tools/SamplePack"),
        .binaryTarget(name: "RedbirdOpenRB", path: ".build/openrb/RedbirdOpenRB.xcframework"),
        .target(
            name: "RedbirdNativeEngine", dependencies: ["RedbirdOpenRB"],
            path: "Sources/RedbirdNativeEngine", publicHeadersPath: "include"
        ),
        .executableTarget(name: "RedbirdDSPCompare", dependencies: ["RedbirdCore"], path: "Tools/DSPCompare"),
        .target(name: "RedbirdReferenceDSP", path: "Sources/RedbirdReferenceDSP"),
        .testTarget(name: "RedbirdReferenceDSPTests", dependencies: ["RedbirdReferenceDSP"], path: "Tests/RedbirdReferenceDSPTests"),
        .executableTarget(name: "RedbirdFoundationProbe", dependencies: ["RedbirdCore"], path: "Tools/FoundationProbe"),
        .target(name: "RealtimeSupport", path: "Sources/RealtimeSupport", publicHeadersPath: "include"),
        .target(name: "RedbirdCore", dependencies: ["RealtimeSupport", "RedbirdReferenceDSP", "RedbirdNativeEngine"], path: "Sources/RedbirdCore", resources: [.copy("Resources/FactorySongs"), .copy("Resources/BuiltinMods")]),
        .testTarget(name: "RedbirdCoreTests", dependencies: ["RedbirdCore", "RealtimeSupport", "RedbirdNativeEngine"], path: "Tests/RedbirdCoreTests"),
        .testTarget(name: "RedbirdAppTests", dependencies: ["Redbird"], path: "Tests/RedbirdAppTests"),
        .executableTarget(name: "RedbirdHost", dependencies: ["Redbird"], path: "Tools/AppHost"),
        .executableTarget(name: "RedbirdAUExtension", dependencies: ["Redbird", "RedbirdCore"], path: "Sources/AudioUnitExtension", linkerSettings: [.unsafeFlags(["-Xlinker", "-e", "-Xlinker", "_NSExtensionMain"])]),
        .target(
            name: "Redbird",
            dependencies: ["RedbirdCore"],
            path: "Sources",
            exclude: ["AudioUnitExtension", "RedbirdCore", "RealtimeSupport", "RedbirdReferenceDSP", "RedbirdNativeEngine"],
            resources: [
                .copy("Assets")
            ]
        )
    ],
    cxxLanguageStandard: .cxx17
)
