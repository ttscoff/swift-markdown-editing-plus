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
}
