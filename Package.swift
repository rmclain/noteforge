// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "NoteForge",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(url: "https://github.com/gonzalezreal/textual", from: "0.5.0"),
        .package(url: "https://github.com/swiftlang/swift-markdown", from: "0.9.0"),
    ],
    targets: [
        // Pure Swift Markdown parsing, outline extraction, frontmatter, and file utilities.
        .target(
            name: "NoteForgeKit",
            dependencies: [
                .product(name: "Markdown", package: "swift-markdown"),
            ]
        ),
        .executableTarget(
            name: "NoteForge",
            dependencies: [
                "NoteForgeKit",
                .product(name: "Textual", package: "textual"),
            ],
            // App code runs on the main thread unless you say otherwise.
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(
            name: "NoteForgeKitTests",
            dependencies: ["NoteForgeKit"]
        ),
    ]
)
