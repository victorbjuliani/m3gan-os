// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "ProvaControle",
    platforms: [.macOS("26.0")],
    targets: [
        // Só tipos, sem framework da Apple: compila também no Linux.
        .target(name: "Leitura"),
        .testTarget(name: "LeituraTests", dependencies: ["Leitura"]),
    ]
)
