// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "LightweightNotes",
    platforms: [.macOS(.v26)],
    products: [.executable(name: "LightweightNotes", targets: ["LightweightNotes"])],
    targets: [
        .executableTarget(name: "LightweightNotes"),
        .testTarget(name: "LightweightNotesTests", dependencies: ["LightweightNotes"])
    ],
    swiftLanguageModes: [.v5]
)
