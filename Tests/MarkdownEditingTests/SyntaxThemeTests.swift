import CoreText
import XCTest
@testable import MarkdownEditing

/// Keeps typing tests off a window undo manager left open by an earlier test.
private final class IsolatedUndoTextView: MarkdownTextView {
    private let ownUndo = UndoManager()
    override var undoManager: UndoManager? { ownUndo }
}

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
        let paper = try load("paper")
        XCTAssertEqual(system.heading, .systemBlue)
        XCTAssertEqual(system.code, .systemPink)
        assertSame(ink.heading, NSColor(srgbRed: 0x1E / 255, green: 0x3A / 255, blue: 0x5F / 255, alpha: 1))
        assertSame(signal.heading, NSColor(srgbRed: 0xB9 / 255, green: 0x1C / 255, blue: 0x1C / 255, alpha: 1))
        assertSame(signal.code, NSColor(srgbRed: 0x15 / 255, green: 0x80 / 255, blue: 0x3D / 255, alpha: 1))
        assertSame(paper.heading, NSColor(srgbRed: 0xB0 / 255, green: 0xB0 / 255, blue: 0xB2 / 255, alpha: 1))
        assertSame(paper.link, NSColor(srgbRed: 0xC9 / 255, green: 0x7B / 255, blue: 0x74 / 255, alpha: 1))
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

    @MainActor
    func testBacktickSpansUseAMonospacedFont() {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        let prose = NSFont.systemFont(ofSize: 16)
        textView.font = prose
        textView.string = "Say `code` please\n\n```\nbody\n```\n"
        let controller = MarkdownEditingController()
        controller.attach(to: textView)
        controller.presentationBaseFont = prose
        let config = MarkdownEditingConfiguration()
        config.set(.syntaxHighlighting, enabled: true)
        controller.configuration = config

        let storage = textView.textStorage
        let ns = textView.string as NSString
        let inline = ns.range(of: "`code`")
        let body = ns.range(of: "body")
        let fence = ns.range(of: "```")
        XCTAssertTrue(isMonospaced(storage?.attribute(.font, at: inline.location, effectiveRange: nil)))
        XCTAssertTrue(isMonospaced(storage?.attribute(.font, at: inline.location + 1, effectiveRange: nil)))
        XCTAssertTrue(isMonospaced(storage?.attribute(.font, at: body.location, effectiveRange: nil)))
        XCTAssertTrue(isMonospaced(storage?.attribute(.font, at: fence.location, effectiveRange: nil)))
        XCTAssertFalse(isMonospaced(storage?.attribute(.font, at: 0, effectiveRange: nil)))
        XCTAssertEqual((textView.typingAttributes[.font] as? NSFont)?.pointSize, prose.pointSize)
        XCTAssertFalse(isMonospaced(textView.typingAttributes[.font]))
    }

    /// The next character inside a fence must be inserted in the code face.
    /// A caret at the end of the line sits on the newline, past the code span,
    /// and used to keep the body font until a word break reshaped the glyph.
    @MainActor
    func testTypingAtTheEndOfAFenceLineUsesTheCodeFont() {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        let prose = NSFont.systemFont(ofSize: 16)
        textView.font = prose
        let fence = "```"
        textView.string = "Say\n\n" + fence + "\nbody\n" + fence + "\n"
        let body = (textView.string as NSString).range(of: "body")
        textView.setSelectedRange(NSRange(location: NSMaxRange(body), length: 0))

        let highlighter = MarkdownSyntaxHighlighter()
        highlighter.presentationBaseFont = prose
        highlighter.refresh(in: textView, enabled: true, limit: 100_000)

        let typing = textView.typingAttributes[.font] as? NSFont
        XCTAssertTrue(isMonospaced(typing))
        XCTAssertEqual(typing?.pointSize ?? 0, prose.pointSize, accuracy: 0.05)
        XCTAssertFalse(isMonospaced(textView.textStorage?.attribute(.font, at: 0, effectiveRange: nil)))
        XCTAssertEqual(textView.font?.fontName, prose.fontName)
    }

    /// Moving the caret does not edit the text, so the typing font has to
    /// follow the selection. The first character inside a fence is inserted
    /// before the next highlight pass.
    @MainActor
    func testMovingTheCaretIntoAFenceUsesTheCodeFont() {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        let prose = NSFont.systemFont(ofSize: 16)
        textView.font = prose
        let fence = "```"
        textView.string = "Say\n\n" + fence + "\nbody\n" + fence + "\n"
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        let controller = MarkdownEditingController()
        controller.attach(to: textView)
        controller.presentationBaseFont = prose
        let config = MarkdownEditingConfiguration()
        config.set(.syntaxHighlighting, enabled: true)
        controller.configuration = config

        XCTAssertFalse(isMonospaced(textView.typingAttributes[.font]))

        let body = (textView.string as NSString).range(of: "body")
        textView.setSelectedRange(NSRange(location: NSMaxRange(body), length: 0))
        // AppKit may copy the previous glyph's font. Put the body face back so
        // this asserts the selection update, not that copy.
        var stale = textView.typingAttributes
        stale[.font] = prose
        textView.typingAttributes = stale
        controller.selectionChanged()
        XCTAssertTrue(isMonospaced(textView.typingAttributes[.font]))

        textView.setSelectedRange(NSRange(location: 0, length: 0))
        var stuck = textView.typingAttributes
        stuck[.font] = NSFont.monospacedSystemFont(ofSize: prose.pointSize, weight: .regular)
        textView.typingAttributes = stuck
        controller.selectionChanged()
        XCTAssertFalse(isMonospaced(textView.typingAttributes[.font]))
    }

    @MainActor
    func testTypingFontFollowsInlineCodeAndAnOpenFence() {
        let prose = NSFont.systemFont(ofSize: 16)
        let highlighter = MarkdownSyntaxHighlighter()
        highlighter.presentationBaseFont = prose

        let inline = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 80))
        inline.font = prose
        inline.string = "Say `code` please"
        let code = (inline.string as NSString).range(of: "`code`")
        inline.setSelectedRange(NSRange(location: code.location + 1, length: 0))
        highlighter.refresh(in: inline, enabled: true, limit: 100_000)
        XCTAssertTrue(isMonospaced(inline.typingAttributes[.font]))

        inline.setSelectedRange(NSRange(location: NSMaxRange(code), length: 0))
        highlighter.refresh(in: inline, enabled: true, limit: 100_000)
        XCTAssertFalse(isMonospaced(inline.typingAttributes[.font]))

        let fence = "```"
        let open = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 120))
        open.font = prose
        open.string = fence + "\n\n" + fence + "\n"
        // The empty line between the markers.
        open.setSelectedRange(NSRange(location: (fence as NSString).length + 1, length: 0))
        highlighter.refresh(in: open, enabled: true, limit: 100_000)
        XCTAssertTrue(isMonospaced(open.typingAttributes[.font]))

        let unclosed = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 80))
        unclosed.font = prose
        unclosed.string = fence + "\n"
        unclosed.setSelectedRange(NSRange(location: (unclosed.string as NSString).length, length: 0))
        highlighter.refresh(in: unclosed, enabled: true, limit: 100_000)
        XCTAssertTrue(isMonospaced(unclosed.typingAttributes[.font]))

        let heading = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 80))
        heading.font = prose
        heading.string = "# Hello\n"
        heading.setSelectedRange(NSRange(location: 3, length: 0))
        highlighter.refresh(in: heading, enabled: true, limit: 100_000)
        let typed = heading.typingAttributes[.font] as? NSFont
        XCTAssertEqual(typed?.pointSize ?? 0, prose.pointSize, accuracy: 0.05)
        XCTAssertFalse(isMonospaced(typed))
    }

    @MainActor
    func testTableRowsUseAMonospacedFont() {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 480, height: 240))
        let prose = NSFont.systemFont(ofSize: 17)
        textView.font = prose
        textView.string = "Before\n\n| Name | Qty |\n| --- | --- |\n| Apple | 2 |\n\nAfter\n"
        let highlighter = MarkdownSyntaxHighlighter()
        highlighter.presentationBaseFont = prose
        highlighter.refresh(in: textView, enabled: true, limit: 100_000)

        let ns = textView.string as NSString
        for word in ["Name", "Qty", "Apple", "---"] {
            let range = ns.range(of: word)
            XCTAssertTrue(isMonospaced(textView.textStorage?.attribute(.font, at: range.location, effectiveRange: nil)), word)
        }
        XCTAssertFalse(isMonospaced(textView.textStorage?.attribute(.font, at: ns.range(of: "Before").location, effectiveRange: nil)))
        XCTAssertFalse(isMonospaced(textView.textStorage?.attribute(.font, at: ns.range(of: "After").location, effectiveRange: nil)))
    }

    @MainActor
    func testAPipeLineWithoutASeparatorStaysInTheBodyFont() {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 480, height: 120))
        let prose = NSFont.systemFont(ofSize: 17)
        textView.font = prose
        textView.string = "Before\n\n| not a table |\n"
        let highlighter = MarkdownSyntaxHighlighter()
        highlighter.presentationBaseFont = prose
        highlighter.refresh(in: textView, enabled: true, limit: 100_000)

        let word = (textView.string as NSString).range(of: "not")
        XCTAssertFalse(isMonospaced(textView.textStorage?.attribute(.font, at: word.location, effectiveRange: nil)))
    }

    @MainActor
    func testTypingAtTheEndOfATableRowUsesTheMonospacedFont() {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 480, height: 200))
        let prose = NSFont.systemFont(ofSize: 17)
        textView.font = prose
        textView.string = "| Name | Qty |\n| --- | --- |\n| Apple | 2 |\n"
        let apple = (textView.string as NSString).range(of: "Apple")
        let line = (textView.string as NSString).lineRange(for: apple)
        textView.setSelectedRange(NSRange(location: NSMaxRange(line) - 1, length: 0))

        let highlighter = MarkdownSyntaxHighlighter()
        highlighter.presentationBaseFont = prose
        highlighter.refresh(in: textView, enabled: true, limit: 100_000)

        XCTAssertTrue(isMonospaced(textView.typingAttributes[.font]))
        XCTAssertEqual((textView.typingAttributes[.font] as? NSFont)?.pointSize ?? 0, prose.pointSize, accuracy: 0.05)
    }

    @MainActor
    func testMovingTheCaretIntoATableUsesTheMonospacedFont() {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 480, height: 200))
        let prose = NSFont.systemFont(ofSize: 17)
        textView.font = prose
        textView.string = "Before\n\n| Name | Qty |\n| --- | --- |\n| Apple | 2 |\n"
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        let controller = MarkdownEditingController()
        controller.attach(to: textView)
        controller.presentationBaseFont = prose
        let config = MarkdownEditingConfiguration()
        config.set(.syntaxHighlighting, enabled: true)
        controller.configuration = config

        let apple = (textView.string as NSString).range(of: "Apple")
        textView.setSelectedRange(NSRange(location: apple.location, length: 0))
        var stale = textView.typingAttributes
        stale[.font] = prose
        textView.typingAttributes = stale
        controller.selectionChanged()
        XCTAssertTrue(isMonospaced(textView.typingAttributes[.font]))

        textView.setSelectedRange(NSRange(location: 0, length: 0))
        var stuck = textView.typingAttributes
        stuck[.font] = NSFont.monospacedSystemFont(ofSize: prose.pointSize, weight: .regular)
        textView.typingAttributes = stuck
        controller.selectionChanged()
        XCTAssertFalse(isMonospaced(textView.typingAttributes[.font]))
    }

    @MainActor
    func testTurningTableMonospaceOffLeavesTheBodyFont() {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 480, height: 200))
        let prose = NSFont.systemFont(ofSize: 17)
        textView.font = prose
        textView.string = "| Name | Qty |\n| --- | --- |\n| Apple | 2 |\n"
        let controller = MarkdownEditingController()
        controller.attach(to: textView)
        controller.presentationBaseFont = prose
        let config = MarkdownEditingConfiguration()
        config.set(.syntaxHighlighting, enabled: true)
        config.set(.tableMonospace, enabled: false)
        controller.configuration = config

        let apple = (textView.string as NSString).range(of: "Apple")
        XCTAssertFalse(isMonospaced(textView.textStorage?.attribute(.font, at: apple.location, effectiveRange: nil)))
        textView.setSelectedRange(NSRange(location: apple.location, length: 0))
        controller.selectionChanged()
        XCTAssertFalse(isMonospaced(textView.typingAttributes[.font]))
    }

    /// A second paint must not touch the storage. Rewriting the base font on
    /// every keystroke shrinks headings and then grows them back, and the page
    /// jumps at the bottom.
    @MainActor
    func testSecondRefreshDoesNotEditStorage() {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 420, height: 240))
        let prose = NSFont.systemFont(ofSize: 17)
        textView.font = prose
        textView.string = "# Hello\n\nBody text stays put.\n"
        let highlighter = MarkdownSyntaxHighlighter()
        highlighter.presentationBaseFont = prose
        highlighter.refresh(in: textView, enabled: true, limit: 100_000)

        let heading = (textView.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize
        XCTAssertEqual(heading ?? 0, prose.pointSize * 1.75, accuracy: 0.05)

        var edits = 0
        let token = NotificationCenter.default.addObserver(
            forName: NSTextStorage.didProcessEditingNotification,
            object: textView.textStorage,
            queue: nil
        ) { _ in
            edits += 1
        }
        highlighter.refresh(in: textView, enabled: true, limit: 100_000)
        NotificationCenter.default.removeObserver(token)

        XCTAssertEqual(edits, 0)
        let again = (textView.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize
        XCTAssertEqual(again ?? 0, heading ?? -1, accuracy: 0.01)
        let body = (textView.string as NSString).range(of: "Body")
        let bodySize = (textView.textStorage?.attribute(.font, at: body.location, effectiveRange: nil) as? NSFont)?.pointSize
        XCTAssertEqual(bodySize ?? 0, prose.pointSize, accuracy: 0.05)
    }

    @MainActor
    func testRemovingAHeadingMarkerReturnsTheBodyFont() {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 420, height: 200))
        let prose = NSFont.systemFont(ofSize: 17)
        textView.font = prose
        textView.string = "# Hello\n"
        let highlighter = MarkdownSyntaxHighlighter()
        highlighter.presentationBaseFont = prose
        highlighter.refresh(in: textView, enabled: true, limit: 100_000)

        textView.textStorage?.replaceCharacters(in: NSRange(location: 0, length: 2), with: "")
        highlighter.refresh(in: textView, enabled: true, limit: 100_000)

        let size = (textView.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize
        XCTAssertEqual(size ?? 0, prose.pointSize, accuracy: 0.05)
    }

    /// New York has no outline for ⌘ or emoji. Painting it back over the
    /// layout manager's fallback is what left those characters blank in Paper.
    @MainActor
    func testSerifRefreshKeepsSymbolAndEmojiFaces() throws {
        guard
            let descriptor = NSFont.systemFont(ofSize: 17).fontDescriptor.withDesign(.serif),
            let serif = NSFont(descriptor: descriptor, size: 17)
        else {
            throw XCTSkip("System serif is unavailable")
        }
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 420, height: 200))
        textView.font = serif
        textView.string = "# ⌘\n\nA 👍 é\n"
        let highlighter = MarkdownSyntaxHighlighter()
        highlighter.presentationBaseFont = serif
        highlighter.refresh(in: textView, enabled: true, limit: 100_000)

        let ns = textView.string as NSString
        let command = ns.range(of: "⌘")
        let thumb = ns.range(of: "👍")
        let accent = ns.range(of: "é")
        let letter = ns.range(of: "A")
        XCTAssertEqual(fontName(in: textView, at: command.location), "AppleSymbols")
        XCTAssertEqual(
            (textView.textStorage?.attribute(.font, at: command.location, effectiveRange: nil) as? NSFont)?.pointSize ?? 0,
            serif.pointSize * 1.75,
            accuracy: 0.05
        )
        XCTAssertEqual(fontName(in: textView, at: thumb.location), "AppleColorEmoji")
        XCTAssertEqual(fontName(in: textView, at: thumb.location + 1), "AppleColorEmoji")
        XCTAssertEqual(fontName(in: textView, at: accent.location), serif.fontName)
        XCTAssertEqual(fontName(in: textView, at: letter.location), serif.fontName)

        var edits = 0
        let token = NotificationCenter.default.addObserver(
            forName: NSTextStorage.didProcessEditingNotification,
            object: textView.textStorage,
            queue: nil
        ) { _ in
            edits += 1
        }
        highlighter.refresh(in: textView, enabled: true, limit: 100_000)
        NotificationCenter.default.removeObserver(token)
        XCTAssertEqual(edits, 0)
    }

    /// A face that already draws the symbol keeps it. The fallback is only
    /// for characters the body face cannot cover.
    @MainActor
    func testSystemFontKeepsItsOwnSymbolGlyph() {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 420, height: 80))
        let prose = NSFont.systemFont(ofSize: 17)
        textView.font = prose
        textView.string = "⌘"
        let highlighter = MarkdownSyntaxHighlighter()
        highlighter.presentationBaseFont = prose
        highlighter.refresh(in: textView, enabled: true, limit: 100_000)
        XCTAssertEqual(fontName(in: textView, at: 0), prose.fontName)
    }

    /// Completion tools place a suggestion with the caret rectangle. A text view
    /// that returns an empty frame for the insertion point gives them nothing to draw.
    @MainActor
    func testCaretFrameIsVisibleToAccessibility() {
        let textView = MarkdownTextView(frame: NSRect(x: 0, y: 0, width: 480, height: 320))
        textView.string = "Hello caret"
        textView.font = NSFont.systemFont(ofSize: 16)
        textView.setSelectedRange(NSRange(location: 6, length: 0))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 320),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.contentView = textView
        window.layoutIfNeeded()
        textView.layoutManager?.ensureLayout(for: textView.textContainer!)

        let frame = textView.accessibilityFrame(for: NSRange(location: 6, length: 0))
        XCTAssertGreaterThan(frame.height, 0)
        XCTAssertTrue(frame.origin.x.isFinite)
        XCTAssertGreaterThan(textView.accessibilityVisibleCharacterRange().length, 0)
        XCTAssertEqual(textView.accessibilityRole(), .textArea)
    }

    /// A detected table switches from the Paper face to the monospaced face.
    /// The layout manager kept the Paper glyph ids, so the monospaced face
    /// drew different letters until a later edit rebuilt the cache.
    @MainActor
    func testPaperTableGlyphsMatchTheFaceAfterTheFontSwitch() {
        let size: CGFloat = 17
        let serif = NSFont(descriptor: NSFont.systemFont(ofSize: size).fontDescriptor.withDesign(.serif)!, size: size)!
        let fallbacks = ["Apple Symbols", "Apple Color Emoji"].map {
            NSFontDescriptor(fontAttributes: [.name: $0])
        }
        let paper = NSFont(descriptor: serif.fontDescriptor.addingAttributes([.cascadeList: fallbacks]), size: size)!

        let textView = IsolatedUndoTextView(frame: NSRect(x: 0, y: 0, width: 520, height: 280))
        textView.font = paper
        textView.markdownController.presentationBaseFont = paper
        textView.markdownController.focusMode = .paragraph
        let config = MarkdownEditingConfiguration()
        config.set(.syntaxHighlighting, enabled: true)
        config.set(.tableMonospace, enabled: true)
        textView.markdownConfiguration = config

        func show(_ text: String) {
            let end = NSRange(location: (textView.string as NSString).length, length: 0)
            textView.insertText(text, replacementRange: end)
            textView.layoutManager?.ensureLayout(for: textView.textContainer!)
            // Same highlight pass the text-change task runs, invoked here so
            // the check does not spin the run loop.
            textView.markdownController.presentationBaseFont = paper
            textView.layoutManager?.ensureLayout(for: textView.textContainer!)
        }

        func mismatches() -> [String] {
            let ns = textView.string as NSString
            guard let layoutManager = textView.layoutManager else { return ["no layout"] }
            var bad: [String] = []
            for i in 0..<ns.length {
                let ch = ns.substring(with: NSRange(location: i, length: 1))
                guard ch.unicodeScalars.allSatisfy({ !CharacterSet.newlines.contains($0) }) else { continue }
                guard let font = textView.textStorage?.attribute(.font, at: i, effectiveRange: nil) as? NSFont else {
                    bad.append("\(i) \(ch) nofont")
                    continue
                }
                var units = Array(ch.utf16)
                var expected: CGGlyph = 0
                guard CTFontGetGlyphsForCharacters(font, &units, &expected, 1) else {
                    bad.append("\(i) \(ch) uncovered \(font.fontName)")
                    continue
                }
                let glyph = layoutManager.glyph(at: layoutManager.glyphIndexForCharacter(at: i))
                if UInt32(glyph) != UInt32(expected) {
                    bad.append("\(i) \(ch) \(font.fontName) glyph \(UInt32(glyph)) expected \(UInt32(expected))")
                }
            }
            return bad
        }

        show("| Name | Type |\n")
        XCTAssertEqual(mismatches(), [])
        XCTAssertFalse(isMonospaced(textView.textStorage?.attribute(.font, at: 0, effectiveRange: nil)))

        show("| --- | --- |\n")
        XCTAssertEqual(mismatches(), [], "separator row")
        XCTAssertTrue(isMonospaced(textView.textStorage?.attribute(.font, at: 0, effectiveRange: nil)))

        show("| Apple | 2 |\n")
        XCTAssertEqual(mismatches(), [], "first data row")
    }

    private func fontName(in textView: NSTextView, at location: Int) -> String? {
        (textView.textStorage?.attribute(.font, at: location, effectiveRange: nil) as? NSFont)?.fontName
    }

    private func isMonospaced(_ value: Any?) -> Bool {
        guard let font = value as? NSFont else { return false }
        return font.fontDescriptor.symbolicTraits.contains(.monoSpace)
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
