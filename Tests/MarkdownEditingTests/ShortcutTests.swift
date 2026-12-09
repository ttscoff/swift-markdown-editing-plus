import AppKit
import XCTest
@testable import MarkdownEditing

final class ShortcutTests: XCTestCase {
    func testSplitIntoLinesChordRoundTrips() {
        let chord = MarkdownKeyChord(key: .character("l"), modifiers: [.control, .shift])
        XCTAssertEqual(chord.storageString, "control+shift+l")
        XCTAssertEqual(chord.displayString, "⌃⇧L")
        XCTAssertEqual(MarkdownKeyChord.decode(chord.storageString), [chord])
        XCTAssertTrue(MarkdownKeyChord.isLegal(chord))
    }

    func testShiftLetterAloneIsIllegal() {
        let chord = MarkdownKeyChord(key: .character("l"), modifiers: .shift)
        XCTAssertFalse(MarkdownKeyChord.isLegal(chord))
    }

    func testFunctionKeyWithoutModifiersIsLegal() {
        let chord = MarkdownKeyChord(key: .f6, modifiers: [])
        XCTAssertTrue(MarkdownKeyChord.isLegal(chord))
        XCTAssertEqual(chord.storageString, "f6")
        XCTAssertEqual(chord.displayString, "F6")
    }

    func testEncodeJoinsChordsWithAComma() {
        let chords = [
            MarkdownKeyChord(key: .f6, modifiers: []),
            MarkdownKeyChord(key: .character("r"), modifiers: [.control, .command])
        ]
        XCTAssertEqual(MarkdownKeyChord.encode(chords), "f6,control+command+r")
        XCTAssertEqual(MarkdownKeyChord.decode("f6,control+command+r"), chords)
    }

    func testDecodeRejectsGarbage() {
        XCTAssertNil(MarkdownKeyChord.decode("not a chord"))
    }

    func testF6ChordIgnoresFunctionFlag() {
        let chord = MarkdownKeyChord(key: .f6, modifiers: [])
        let functionKey = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: .function,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "",
            charactersIgnoringModifiers: "",
            isARepeat: false,
            keyCode: 97
        )!
        XCTAssertTrue(chord.matches(functionKey))

        let commandKey = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: .command,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "",
            charactersIgnoringModifiers: "",
            isARepeat: false,
            keyCode: 97
        )!
        XCTAssertFalse(chord.matches(commandKey))
    }

    func testFunctionModifierIsNotStoredOnTheChord() {
        let chord = MarkdownKeyChord(key: .f6, modifiers: [.function])
        let empty = MarkdownKeyChord(key: .f6, modifiers: [])
        XCTAssertEqual(chord, empty)
        XCTAssertEqual(chord.storageString, "f6")
        XCTAssertEqual(MarkdownKeyChord.decode(chord.storageString), [empty])

        let functionKey = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: .function,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "",
            charactersIgnoringModifiers: "",
            isARepeat: false,
            keyCode: 97
        )!
        XCTAssertTrue(chord.matches(functionKey))
    }

    func testMissingDefaultsKeyUsesTheDefaultChord() {
        let defaults = UserDefaults(suiteName: "ShortcutTests.\(UUID().uuidString)")!
        let config = MarkdownEditingConfiguration(defaults: defaults)
        config.bind(.splitIntoLines, key: "markdownEditing.shortcut.splitIntoLines", defaults: defaults)
        XCTAssertEqual(
            config.shortcuts(for: .splitIntoLines),
            [MarkdownKeyChord(key: .character("l"), modifiers: [.control, .shift])]
        )
    }

    func testEmptyDefaultsStringClearsTheChord() {
        let defaults = UserDefaults(suiteName: "ShortcutTests.\(UUID().uuidString)")!
        defaults.set("", forKey: "markdownEditing.shortcut.splitIntoLines")
        let config = MarkdownEditingConfiguration(defaults: defaults)
        config.bind(.splitIntoLines, key: "markdownEditing.shortcut.splitIntoLines", defaults: defaults)
        XCTAssertEqual(config.shortcuts(for: .splitIntoLines), [])
    }

    func testSetRejectsAShiftLetterAndKeepsThePreviousChords() {
        let config = MarkdownEditingConfiguration()
        let before = config.shortcuts(for: .bold)
        XCTAssertFalse(config.set(.bold, shortcuts: [MarkdownKeyChord(key: .character("l"), modifiers: .shift)]))
        XCTAssertEqual(config.shortcuts(for: .bold), before)
    }

    func testSetReplacesTheDefaultAndIgnoresABoundKey() {
        let defaults = UserDefaults(suiteName: "ShortcutTests.\(UUID().uuidString)")!
        defaults.set("control+shift+l", forKey: "markdownEditing.shortcut.splitIntoLines")
        let config = MarkdownEditingConfiguration(defaults: defaults)
        config.bind(.splitIntoLines, key: "markdownEditing.shortcut.splitIntoLines", defaults: defaults)
        let replacement = MarkdownKeyChord(key: .character("0"), modifiers: [.command, .shift])
        XCTAssertTrue(config.set(.splitIntoLines, shortcuts: [replacement]))
        XCTAssertEqual(config.shortcuts(for: .splitIntoLines), [replacement])
    }

    func testUnparseableDefaultsStringFallsThroughToTheDefault() {
        let defaults = UserDefaults(suiteName: "ShortcutTests.\(UUID().uuidString)")!
        defaults.set("not a chord", forKey: "markdownEditing.shortcut.bold")
        let config = MarkdownEditingConfiguration(defaults: defaults)
        config.bind(.bold, key: "markdownEditing.shortcut.bold", defaults: defaults)
        XCTAssertEqual(
            config.shortcuts(for: .bold),
            [MarkdownKeyChord(key: .character("b"), modifiers: .command)]
        )
    }

    func testProviderBeatsABoundDefaultsString() {
        let defaults = UserDefaults(suiteName: "ShortcutTests.\(UUID().uuidString)")!
        defaults.set("control+shift+l", forKey: "markdownEditing.shortcut.splitIntoLines")
        let config = MarkdownEditingConfiguration(defaults: defaults)
        config.bind(.splitIntoLines, key: "markdownEditing.shortcut.splitIntoLines", defaults: defaults)
        let replacement = [MarkdownKeyChord(key: .character("0"), modifiers: [.command, .shift])]
        config.bind(.splitIntoLines) { replacement }
        XCTAssertEqual(config.shortcuts(for: .splitIntoLines), replacement)
    }

    func testEmptyProviderClearsTheCommand() {
        let config = MarkdownEditingConfiguration()
        config.bind(.bold) { [] }
        XCTAssertEqual(config.shortcuts(for: .bold), [])
    }
}

@MainActor
final class ShortcutHarness {
    let window: NSWindow
    let textView: MarkdownTextView

    init(_ text: String) {
        let frame = NSRect(x: 0, y: 0, width: 480, height: 320)
        window = NSWindow(
            contentRect: frame,
            styleMask: [.titled, .resizable],
            backing: .buffered,
            defer: false
        )
        let view = MarkdownTextView(frame: frame)
        view.string = text
        view.allowsUndo = true
        textView = view
        window.contentView = view
    }
}

private func event(_ characters: String, flags: NSEvent.ModifierFlags) -> NSEvent {
    NSEvent.keyEvent(
        with: .keyDown,
        location: .zero,
        modifierFlags: flags,
        timestamp: 0,
        windowNumber: 0,
        context: nil,
        characters: characters,
        charactersIgnoringModifiers: characters,
        isARepeat: false,
        keyCode: 0
    )!
}

@MainActor
final class ShortcutKeyTests: XCTestCase {
    func testDefaultControlShiftLSplits() {
        let harness = ShortcutHarness("alpha\nbeta")
        harness.textView.setSelectedRange(NSRange(location: 0, length: 10))
        XCTAssertTrue(harness.textView.markdownController.handleKeyDown(event("l", flags: [.control, .shift])))
        XCTAssertEqual(harness.textView.markdownController.multiCursorRanges.count, 2)
    }

    func testDefaultCommandBBolds() {
        let harness = ShortcutHarness("alpha")
        harness.textView.setSelectedRange(NSRange(location: 0, length: 5))
        XCTAssertTrue(harness.textView.markdownController.handleKeyDown(event("b", flags: .command)))
        XCTAssertEqual(harness.textView.string, "**alpha**")
    }

    func testReplacedChordHandlesTheCommandAndTheOldChordDoesNot() {
        let harness = ShortcutHarness("alpha\nbeta")
        harness.textView.setSelectedRange(NSRange(location: 0, length: 10))
        XCTAssertTrue(harness.textView.markdownConfiguration.set(
            .splitIntoLines,
            shortcuts: [MarkdownKeyChord(key: .character("0"), modifiers: [.command, .shift])]
        ))
        XCTAssertFalse(harness.textView.markdownController.handleKeyDown(event("l", flags: [.control, .shift])))
        XCTAssertEqual(harness.textView.string, "alpha\nbeta")
        XCTAssertTrue(harness.textView.markdownController.handleKeyDown(event("0", flags: [.command, .shift])))
        XCTAssertEqual(harness.textView.markdownController.multiCursorRanges.count, 2)
    }

    func testClearedSplitDoesNotChangeTheText() {
        let harness = ShortcutHarness("alpha\nbeta")
        harness.textView.setSelectedRange(NSRange(location: 0, length: 10))
        XCTAssertTrue(harness.textView.markdownConfiguration.set(.splitIntoLines, shortcuts: []))
        XCTAssertFalse(harness.textView.markdownController.handleKeyDown(event("l", flags: [.control, .shift])))
        XCTAssertEqual(harness.textView.string, "alpha\nbeta")
    }

    func testEarlierCommandWinsASharedChord() {
        let harness = ShortcutHarness("alpha")
        harness.textView.setSelectedRange(NSRange(location: 0, length: 5))
        let shared = MarkdownKeyChord(key: .character("b"), modifiers: .command)
        XCTAssertTrue(harness.textView.markdownConfiguration.set(.italic, shortcuts: [shared]))
        XCTAssertTrue(harness.textView.markdownController.handleKeyDown(event("b", flags: .command)))
        XCTAssertEqual(harness.textView.string, "**alpha**")
    }

    func testItalicTakesCommandBWhenBoldNoLongerListsIt() {
        let harness = ShortcutHarness("alpha")
        harness.textView.setSelectedRange(NSRange(location: 0, length: 5))
        XCTAssertTrue(harness.textView.markdownConfiguration.set(
            .bold,
            shortcuts: [MarkdownKeyChord(key: .character("b"), modifiers: [.command, .shift])]
        ))
        XCTAssertTrue(harness.textView.markdownConfiguration.set(
            .italic,
            shortcuts: [MarkdownKeyChord(key: .character("b"), modifiers: .command)]
        ))
        XCTAssertTrue(harness.textView.markdownController.handleKeyDown(event("b", flags: .command)))
        XCTAssertEqual(harness.textView.string, "_alpha_")
    }

    func testFeatureOffLetsTheLaterCommandRun() {
        let harness = ShortcutHarness("alpha")
        harness.textView.setSelectedRange(NSRange(location: 0, length: 5))
        harness.textView.markdownConfiguration.set(.boldItalic, enabled: false)
        XCTAssertTrue(harness.textView.markdownConfiguration.set(
            .link,
            shortcuts: [MarkdownKeyChord(key: .character("b"), modifiers: .command)]
        ))
        XCTAssertTrue(harness.textView.markdownController.handleKeyDown(event("b", flags: .command)))
        XCTAssertEqual(harness.textView.string, "[alpha]()")
    }

    func testOptionShiftCommandEqualsIncreasesAPlainLine() {
        let harness = ShortcutHarness("hello")
        harness.textView.setSelectedRange(NSRange(location: 0, length: 0))
        XCTAssertTrue(harness.textView.markdownController.handleKeyDown(
            event("=", flags: [.option, .command, .shift])
        ))
        XCTAssertEqual(harness.textView.string, "# hello")
    }

    func testDeclinedCommandLeavesExtraCarets() {
        let harness = ShortcutHarness("alpha\nbeta")
        harness.textView.setSelectedRange(NSRange(location: 0, length: 10))
        XCTAssertTrue(harness.textView.markdownController.handleKeyDown(event("l", flags: [.control, .shift])))
        XCTAssertEqual(harness.textView.markdownController.multiCursorRanges.count, 2)
        harness.textView.markdownConfiguration.set(.boldItalic, enabled: false)
        XCTAssertTrue(harness.textView.markdownConfiguration.set(
            .splitIntoLines,
            shortcuts: [MarkdownKeyChord(key: .character("b"), modifiers: .command)]
        ))
        _ = harness.textView.markdownController.handleKeyDown(event("b", flags: .command))
        XCTAssertEqual(harness.textView.string, "alpha\nbeta")
        XCTAssertEqual(harness.textView.markdownController.multiCursorRanges.count, 2)
    }
}
