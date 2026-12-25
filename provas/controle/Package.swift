// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "ProvaControle",
    platforms: [.macOS("26.0")],
    products: [.library(name: "Leitura", targets: ["Leitura"])],
    targets: [
        // Só tipos, sem framework da Apple: compila também no Linux.
        .target(name: "Leitura"),
        .testTarget(name: "LeituraTests", dependencies: ["Leitura"]),
        // O percurso da janela, o ajuste que se desfaz e as contagens, também sem framework da Apple.
        .target(name: "Percurso", dependencies: ["Leitura"]),
        .testTarget(name: "PercursoTests", dependencies: ["Percurso"]),
    ]
)

#if os(macOS)
    package.products += [
        .library(name: "LeituraNoMac", targets: ["LeituraNoMac", "Percurso"]),
        .executable(name: "JanelaDeTeste", targets: ["JanelaDeTeste"]),
    ]
    package.targets += [
        .target(name: "LeituraNoMac", dependencies: ["Percurso"]),
        .executableTarget(name: "ContarJanela", dependencies: ["LeituraNoMac"]),
        .executableTarget(name: "JanelaDeTeste", path: "Tests/JanelaDeTeste"),
        .testTarget(name: "LeituraNoMacTests", dependencies: ["LeituraNoMac", "ContarJanela", "JanelaDeTeste"]),
    ]
#endif
