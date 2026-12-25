// swift-tools-version: 6.1
import PackageDescription

// Rode o `mac/ponte.sh` antes: a parte comum vem do pacote do app. Fica num pacote separado para
// a leitura do Mac não depender da ponte.
let package = Package(
    name: "Simulacao",
    platforms: [.macOS("26.0")],
    dependencies: [.package(name: "ProvaControle", path: ".."), .package(path: "../../../mac")],
    targets: [
        // Sem framework só da Apple: compila também no Linux.
        .target(
            name: "Simulacao",
            dependencies: [
                .product(name: "Leitura", package: "ProvaControle"), .product(name: "M3ganNucleo", package: "mac"),
            ]),
        .testTarget(name: "SimulacaoTests", dependencies: ["Simulacao"]),
    ]
)

#if os(macOS)
    package.products += [.library(name: "SimulacaoNoMac", targets: ["SimulacaoNoMac"])]
    package.targets += [
        .target(
            name: "SimulacaoNoMac",
            dependencies: [
                "Simulacao", .product(name: "LeituraNoMac", package: "ProvaControle"),
                .product(name: "M3ganApps", package: "mac"),
            ]),
        // O app. Só a janela: os textos vêm de `Simulacao`.
        .executableTarget(
            name: "JanelaDaSimulacao", dependencies: ["SimulacaoNoMac"], resources: [.copy("Recursos")]),
        .testTarget(name: "JanelaDaSimulacaoTests", dependencies: ["JanelaDaSimulacao", "SimulacaoNoMac"]),
        .executableTarget(name: "EscutaDeTeste", dependencies: ["SimulacaoNoMac"], path: "Tests/EscutaDeTeste"),
        .testTarget(name: "SimulacaoNoMacTests", dependencies: ["SimulacaoNoMac", "EscutaDeTeste"]),
    ]
#endif
