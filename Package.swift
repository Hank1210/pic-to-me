// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "PicToMe",
    platforms: [.macOS(.v14)],
    products: [
        // Eigenes Produkt, damit andere -to-me-Apps die Bildlogik einbinden können.
        .library(name: "ImageEngine", targets: ["ImageEngine"]),
        .library(name: "RenameEngine", targets: ["RenameEngine"]),
        .executable(name: "PicToMeApp", targets: ["PicToMeApp"]),
    ],
    dependencies: [
        // Gemeinsames Fenster-Gerüst der to-me-Apps.
        // Lokal mitentwickeln: swift package edit to-me-kit --path ../to-me-kit
        .package(url: "https://github.com/Hank1210/to-me-kit.git", from: "1.1.0"),
    ],
    targets: [
        // Die gesamte Bildlogik, testbar und ohne Oberfläche.
        .target(name: "ImageEngine", dependencies: ["CWebP"]),
        // Encoder von libwebp (C), unveränderter Quellcode; siehe THIRD_PARTY_NOTICES.md.
        .target(name: "CWebP", cSettings: [.headerSearchPath("libwebp")]),
        // Namensmuster, Konfliktprüfung, Umbenennen und Rückgängig, ebenfalls ohne Oberfläche.
        .target(name: "RenameEngine"),
        // SwiftUI-App, bleibt dünn.
        .executableTarget(name: "PicToMeApp", dependencies: ["ImageEngine", "RenameEngine", .product(name: "ToMeKit", package: "to-me-kit")]),
        .testTarget(name: "ImageEngineTests", dependencies: ["ImageEngine", "CWebP"]),
        .testTarget(name: "RenameEngineTests", dependencies: ["RenameEngine"]),
        .testTarget(name: "PicToMeAppTests", dependencies: ["PicToMeApp", "ImageEngine", "RenameEngine", .product(name: "ToMeKit", package: "to-me-kit")]),
    ]
)
