// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "ProvaVoz",
    platforms: [.macOS("26.0")],
    targets: [
        // Swift puro, sem framework só da Apple: compila também no Linux.
        .target(name: "MedicaoDeVoz"),
        .testTarget(name: "MedicaoDeVozTests", dependencies: ["MedicaoDeVoz"]),
    ]
)
