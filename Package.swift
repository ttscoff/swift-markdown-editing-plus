// swift-tools-version: 5.9
import Foundation
import PackageDescription

let demoInfoPlist = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .appendingPathComponent("Demo/Info.plist")
    .path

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
            exclude: ["Info.plist"],
            resources: [
                .copy("SyntaxThemes")
            ],
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", demoInfoPlist
                ])
            ]
        ),
        .testTarget(
            name: "MarkdownEditingTests",
            dependencies: ["MarkdownEditing"],
            path: "Tests/MarkdownEditingTests"
        )
    ]
)
