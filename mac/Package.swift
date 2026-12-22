// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "M3gan",
    products: [
        .library(name: "M3ganNucleo", targets: ["M3ganNucleo"])
    ],
    targets: [
        // Swift puro, sem framework da Apple: compila também no Linux.
        .target(name: "M3ganNucleo"),
        .testTarget(name: "M3ganNucleoTests", dependencies: ["M3ganNucleo"]),
    ]
)
