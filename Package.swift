// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "PicToMe",
    platforms: [.macOS(.v14)],
    products: [
        // Eigenes Produkt, damit andere -to-me-Apps die Bildlogik einbinden können.
        .library(name: "ImageEngine", targets: ["ImageEngine"]),
        .executable(name: "PicToMeApp", targets: ["PicToMeApp"]),
    ],
    targets: [
        // Die gesamte Bildlogik, testbar und ohne Oberfläche.
        .target(name: "ImageEngine"),
        // SwiftUI-App, bleibt dünn.
        .executableTarget(name: "PicToMeApp", dependencies: ["ImageEngine"]),
        .testTarget(name: "ImageEngineTests", dependencies: ["ImageEngine"]),
        .testTarget(name: "PicToMeAppTests", dependencies: ["PicToMeApp", "ImageEngine"]),
    ]
)
