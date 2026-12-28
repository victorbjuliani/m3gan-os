// swift-tools-version: 6.1
import PackageDescription

// `Gerado/` vem do `ponte.sh`, que precisa rodar antes.
let package = Package(
    name: "M3gan",
    // O mínimo que o código de hoje pede.
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "M3ganNucleo", targets: ["M3ganNucleo"]),
        .library(name: "M3ganApps", targets: ["M3ganApps"]),
        .library(name: "M3ganRegistro", targets: ["M3ganRegistro"]),
        .library(name: "M3ganPresenca", targets: ["M3ganPresenca"]),
    ],
    targets: [
        .systemLibrary(name: "m3gan_ponteFFI", path: "Gerado/cabecalho"),
        // O que o UniFFI gera, ligado à biblioteca em Rust.
        .target(
            name: "Ponte",
            dependencies: ["m3gan_ponteFFI"],
            path: "Gerado/swift",
            linkerSettings: [
                .unsafeFlags(["-L\(Context.packageDirectory)/Gerado/biblioteca"]),
                .linkedLibrary("m3gan_ponte"),
                // A conexão segura confere os certificados com o macOS.
                .linkedFramework("Security", .when(platforms: [.macOS])),
            ]
        ),
        .target(name: "M3ganNucleo", dependencies: ["Ponte"]),
        .executableTarget(name: "ProvaDaPonte", dependencies: ["M3ganNucleo"]),
        .testTarget(name: "M3ganNucleoTests", dependencies: ["M3ganNucleo"]),
        .target(name: "M3ganApps"),
        .testTarget(name: "M3ganAppsTests", dependencies: ["M3ganApps"]),
        // O que a janela do registro mostra e faz, sem tela.
        .target(name: "M3ganRegistro"),
        .testTarget(name: "M3ganRegistroTests", dependencies: ["M3ganRegistro"]),
        // O registro em disco, para ela e para o app.
        .target(name: "M3ganRegistroNoDisco", dependencies: ["M3ganNucleo", "M3ganRegistro"]),
        .testTarget(
            name: "M3ganRegistroNoDiscoTests",
            dependencies: ["M3ganRegistroNoDisco", "M3ganNucleo", "M3ganRegistro"]),
        // O desenho dela. No Linux, os arquivos ficam vazios.
        .target(name: "M3ganJanelaDoRegistro", dependencies: ["M3ganRegistro", "M3ganPresenca"]),
        .testTarget(
            name: "M3ganJanelaDoRegistroTests",
            dependencies: ["M3ganJanelaDoRegistro", "M3ganRegistro"]),
        // Pose, cores e contas de lugar, sem tela, para testar também no Linux.
        .target(name: "M3ganPresenca", dependencies: ["M3ganNucleo"]),
        .testTarget(name: "M3ganPresencaTests", dependencies: ["M3ganPresenca"]),
        // As janelas e o desenho do rosto. Do conteúdo, o Linux só compila o texto do shader.
        .target(name: "M3ganVisual", dependencies: ["M3ganPresenca"]),
        .testTarget(name: "M3ganVisualTests", dependencies: ["M3ganVisual", "M3ganPresenca"]),
        // O app. Por enquanto, abre as janelas e o registro.
        .executableTarget(
            name: "M3gan", dependencies: ["M3ganVisual", "M3ganPresenca", "M3ganRegistroNoDisco"]),
    ]
)
