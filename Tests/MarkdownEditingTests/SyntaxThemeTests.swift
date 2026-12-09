import XCTest
@testable import MarkdownEditing

final class SyntaxThemeTests: XCTestCase {
    func testHexOverridesOnlyTheNamedRoles() throws {
        let json = ##"{"heading":"#3B6FE0","code":"c43b6e"}"##
        let colors = try MarkdownSyntaxHighlighter.Colors(themeJSON: Data(json.utf8))
        assertSame(colors.heading, NSColor(srgbRed: 0x3B / 255, green: 0x6F / 255, blue: 0xE0 / 255, alpha: 1))
        assertSame(colors.code, NSColor(srgbRed: 0xC4 / 255, green: 0x3B / 255, blue: 0x6E / 255, alpha: 1))
        XCTAssertEqual(colors.emphasis, .systemPurple)
        XCTAssertEqual(colors.link, .systemTeal)
    }

    func testNamedSystemColorAndShortHex() throws {
        let json = ##"{"link":"systemTeal","quote":"#abc","fence":"#33669980"}"##
        let colors = try MarkdownSyntaxHighlighter.Colors(themeJSON: Data(json.utf8))
        XCTAssertEqual(colors.link, .systemTeal)
        assertSame(colors.quote, NSColor(srgbRed: 0xAA / 255, green: 0xBB / 255, blue: 0xCC / 255, alpha: 1))
        assertSame(
            colors.fence,
            NSColor(srgbRed: 0x33 / 255, green: 0x66 / 255, blue: 0x99 / 255, alpha: 0x80 / 255)
        )
    }

    func testBoldAndItalicFollowEmphasisUnlessSet() throws {
        let shared = ##"{"emphasis":"#112233"}"##
        let sharedColors = try MarkdownSyntaxHighlighter.Colors(themeJSON: Data(shared.utf8))
        assertSame(sharedColors.emphasis, NSColor(srgbRed: 0x11 / 255, green: 0x22 / 255, blue: 0x33 / 255, alpha: 1))
        assertSame(sharedColors.bold, sharedColors.emphasis)
        assertSame(sharedColors.italic, sharedColors.emphasis)

        let split = ##"{"emphasis":"#112233","bold":"#ff0000","italic":"systemIndigo"}"##
        let splitColors = try MarkdownSyntaxHighlighter.Colors(themeJSON: Data(split.utf8))
        assertSame(splitColors.bold, NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        XCTAssertEqual(splitColors.italic, .systemIndigo)
        assertSame(splitColors.emphasis, NSColor(srgbRed: 0x11 / 255, green: 0x22 / 255, blue: 0x33 / 255, alpha: 1))
    }

    func testCommentDefaultsToTertiaryLabelAndCanBeOverridden() throws {
        let untouched = try MarkdownSyntaxHighlighter.Colors(themeJSON: Data("{}".utf8))
        XCTAssertEqual(untouched.comment, .tertiaryLabelColor)

        let json = ##"{"comment":"#9CA3AF"}"##
        let colors = try MarkdownSyntaxHighlighter.Colors(themeJSON: Data(json.utf8))
        assertSame(colors.comment, NSColor(srgbRed: 0x9C / 255, green: 0xA3 / 255, blue: 0xAF / 255, alpha: 1))
    }

    func testUnknownKeyIsIgnored() throws {
        let json = #"{"heading":"systemBlue","font":"Georgia"}"#
        let colors = try MarkdownSyntaxHighlighter.Colors(themeJSON: Data(json.utf8))
        XCTAssertEqual(colors.heading, .systemBlue)
    }

    func testInvalidColorNamesTheKey() {
        let json = #"{"list":"nope"}"#
        XCTAssertThrowsError(try MarkdownSyntaxHighlighter.Colors(themeJSON: Data(json.utf8))) { error in
            XCTAssertEqual(
                error as? MarkdownSyntaxThemeError,
                .invalidColor(key: "list", value: "nope")
            )
        }
    }

    func testInvalidJSON() {
        XCTAssertThrowsError(try MarkdownSyntaxHighlighter.Colors(themeJSON: Data("[]".utf8))) { error in
            XCTAssertEqual(error as? MarkdownSyntaxThemeError, .invalidJSON)
        }
    }

    func testDemoSyntaxThemeFilesParse() throws {
        let folder = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Demo/SyntaxThemes")
        func load(_ name: String) throws -> MarkdownSyntaxHighlighter.Colors {
            try MarkdownSyntaxHighlighter.Colors(
                themeFile: folder.appendingPathComponent("\(name).json")
            )
        }
        let system = try load("system")
        let ink = try load("ink")
        let signal = try load("signal")
        let hearth = try load("hearth")
        XCTAssertEqual(system.heading, .systemBlue)
        XCTAssertEqual(system.code, .systemPink)
        assertSame(ink.heading, NSColor(srgbRed: 0x1E / 255, green: 0x3A / 255, blue: 0x5F / 255, alpha: 1))
        assertSame(signal.heading, NSColor(srgbRed: 0xB9 / 255, green: 0x1C / 255, blue: 0x1C / 255, alpha: 1))
        assertSame(signal.code, NSColor(srgbRed: 0x15 / 255, green: 0x80 / 255, blue: 0x3D / 255, alpha: 1))
        assertSame(hearth.heading, NSColor(srgbRed: 0x12 / 255, green: 0x74 / 255, blue: 0x75 / 255, alpha: 1))
        assertSame(hearth.emphasis, NSColor(srgbRed: 0xF2 / 255, green: 0x54 / 255, blue: 0x2D / 255, alpha: 1))
        assertSame(hearth.code, NSColor(srgbRed: 0x0E / 255, green: 0x95 / 255, blue: 0x94 / 255, alpha: 1))
        assertSame(hearth.bold, NSColor(srgbRed: 0x56 / 255, green: 0x2C / 255, blue: 0x2C / 255, alpha: 1))
    }

    func testThemeFileRoundTrip() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("syntax-theme-\(UUID().uuidString).json")
        try ##"{"heading":"#010203"}"##.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }
        let colors = try MarkdownSyntaxHighlighter.Colors(themeFile: url)
        assertSame(colors.heading, NSColor(srgbRed: 1 / 255, green: 2 / 255, blue: 3 / 255, alpha: 1))
    }

    @MainActor
    func testControllerAppliesSyntaxColors() {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 120))
        textView.string = "# Hello"
        let controller = MarkdownEditingController()
        controller.attach(to: textView)
        let config = MarkdownEditingConfiguration()
        config.set(.syntaxHighlighting, enabled: true)
        controller.configuration = config

        let red = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        controller.syntaxColors = MarkdownSyntaxHighlighter.Colors(
            heading: red,
            emphasis: .systemPurple,
            code: .systemPink,
            link: .systemTeal,
            quote: .systemGray,
            list: .systemOrange,
            fence: .systemBrown
        )

        let painted = textView.layoutManager?.temporaryAttribute(
            .foregroundColor,
            atCharacterIndex: 0,
            effectiveRange: nil
        ) as? NSColor
        XCTAssertEqual(painted, red)
    }

    private func assertSame(
        _ actual: NSColor,
        _ expected: NSColor,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard
            let left = actual.usingColorSpace(.sRGB),
            let right = expected.usingColorSpace(.sRGB)
        else {
            XCTFail("color could not be converted to sRGB", file: file, line: line)
            return
        }
        XCTAssertEqual(left.redComponent, right.redComponent, accuracy: 0.002, file: file, line: line)
        XCTAssertEqual(left.greenComponent, right.greenComponent, accuracy: 0.002, file: file, line: line)
        XCTAssertEqual(left.blueComponent, right.blueComponent, accuracy: 0.002, file: file, line: line)
        XCTAssertEqual(left.alphaComponent, right.alphaComponent, accuracy: 0.002, file: file, line: line)
    }
}
