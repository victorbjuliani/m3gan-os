// swift-tools-version: 6.1
import PackageDescription

// `Gerado/` vem do `ponte.sh`, que precisa rodar antes.
let package = Package(
    name: "M3gan",
    // O mínimo que o código de hoje pede.
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "M3ganNucleo", targets: ["M3ganNucleo"])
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
            ]
        ),
        .target(name: "M3ganNucleo", dependencies: ["Ponte"]),
        .executableTarget(name: "ProvaDaPonte", dependencies: ["M3ganNucleo"]),
        .testTarget(name: "M3ganNucleoTests", dependencies: ["M3ganNucleo"]),
    ]
)
