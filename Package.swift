// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MarkdownEditing",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "MarkdownEditing",
            targets: ["MarkdownEditing"]
        ),
        .executable(
            name: "MarkdownEditingDemo",
            targets: ["MarkdownEditingDemo"]
        )
    ],
    targets: [
        .target(
            name: "MarkdownEditing",
            path: "Sources/MarkdownEditing"
        ),
        .executableTarget(
            name: "MarkdownEditingDemo",
            dependencies: ["MarkdownEditing"],
            path: "Demo",
            resources: [
                .copy("syntax-theme.json")
            ]
        ),
        .testTarget(
            name: "MarkdownEditingTests",
            dependencies: ["MarkdownEditing"],
            path: "Tests/MarkdownEditingTests"
        )
    ]
)
