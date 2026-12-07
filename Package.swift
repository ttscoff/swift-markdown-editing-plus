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
        )
    ],
    targets: [
        .target(
            name: "MarkdownEditing",
            path: "Sources/MarkdownEditing"
        ),
        .testTarget(
            name: "MarkdownEditingTests",
            dependencies: ["MarkdownEditing"],
            path: "Tests/MarkdownEditingTests"
        )
    ]
)
