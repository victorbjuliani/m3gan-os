// swift-tools-version: 6.0
// Prova que dá para usar a biblioteca do Freefall sem o app dele.
import PackageDescription

let package = Package(
    name: "ProvaDeUso",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../freefall/app")],
    targets: [
        .executableTarget(name: "ProvaDeUso", dependencies: [.product(name: "FreefallClient", package: "app")])
    ]
)
