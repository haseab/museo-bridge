// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "MuseoBridge",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../museo-kit")],
    targets: [
        .executableTarget(name: "MuseoBridge", dependencies: [.product(name: "MuseoMac", package: "museo-kit")], linkerSettings: [.linkedLibrary("sqlite3")]),
    ],
    swiftLanguageModes: [.v5]
)
