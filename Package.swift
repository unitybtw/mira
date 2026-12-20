// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Mira",
    platforms: [.macOS("15.4")],
    targets: [
        .executableTarget(
            name: "Mira",
            path: "Sources/Mira",
            swiftSettings: [.swiftLanguageMode(.v5)],
            // Apple Intelligence (macOS 26+) yoksa uygulama yine açılsın diye zayıf bağlanır.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-weak_framework", "-Xlinker", "FoundationModels"])]
        )
    ]
)
