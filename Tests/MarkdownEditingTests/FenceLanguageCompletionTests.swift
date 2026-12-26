import AppKit
import XCTest
@testable import MarkdownEditing

final class FenceLineLanguageTests: XCTestCase {
    func testCPlusPlusFenceLineIsRecognized() {
        let fence = LineHelpers.isFenceLine("```c++")
        XCTAssertEqual(fence?.marker, "```")
        XCTAssertEqual(fence?.language, "c++")
    }

    func testCSharpFenceLineIsRecognized() {
        let fence = LineHelpers.isFenceLine("```c#")
        XCTAssertEqual(fence?.marker, "```")
        XCTAssertEqual(fence?.language, "c#")
    }

    func testBareFenceOpenerIsStillAFenceLine() {
        let fence = LineHelpers.isFenceLine("```")
        XCTAssertEqual(fence?.marker, "```")
        XCTAssertEqual(fence?.language, "")
    }

    func testSwiftFenceLineIsStillRecognized() {
        let fence = LineHelpers.isFenceLine("```swift")
        XCTAssertEqual(fence?.marker, "```")
        XCTAssertEqual(fence?.language, "swift")
    }

    func testFenceLineWithSecondInfoWordIsStillRejected() {
        XCTAssertNil(LineHelpers.isFenceLine("```swift title"))
    }
}

final class FenceLanguageIdentifierTests: XCTestCase {
    func testSnapshotIncludesNamesAndAliases() {
        let all = Set(FenceLanguageIdentifiers.all)
        XCTAssertTrue(all.contains("javascript"))
        XCTAssertTrue(all.contains("js"))
        XCTAssertTrue(all.contains("c++"))
        XCTAssertTrue(all.contains("c#"))
        XCTAssertTrue(all.contains("emacs-lisp"))
        XCTAssertTrue(all.contains("csharp"))
        XCTAssertTrue(all.contains("md"))
    }

    func testSnapshotOmitsFileExtensions() {
        XCTAssertFalse(FenceLanguageIdentifiers.all.contains(".js"))
        XCTAssertFalse(FenceLanguageIdentifiers.all.contains(".swift"))
    }

    func testSnapshotIsLowercaseAndUnique() {
        let all = FenceLanguageIdentifiers.all
        XCTAssertEqual(all, all.map { $0.lowercased() })
        XCTAssertEqual(all.count, Set(all).count)
        XCTAssertFalse(all.contains(where: { $0.contains(where: \.isWhitespace) }))
    }
}

final class FenceLanguageCompletionEngineTests: XCTestCase {
    func testBareFenceIsNotAContext() {
        let text = "```"
        let ctx = FenceLanguageCompletion.context(in: text, at: (text as NSString).length)
        XCTAssertEqual(ctx, .none)
    }

    func testPartialLanguageIsAContext() {
        let text = "```j"
        let ctx = FenceLanguageCompletion.context(in: text, at: (text as NSString).length)
        XCTAssertEqual((text as NSString).substring(with: ctx.range), "j")
    }

    func testTildeFenceIsAContext() {
        let text = "~~~py"
        let ctx = FenceLanguageCompletion.context(in: text, at: (text as NSString).length)
        XCTAssertEqual((text as NSString).substring(with: ctx.range), "py")
    }

    func testIndentedOpenerIsAContext() {
        let text = "   ```j"
        let ctx = FenceLanguageCompletion.context(in: text, at: (text as NSString).length)
        XCTAssertEqual((text as NSString).substring(with: ctx.range), "j")
    }

    func testClosingFenceIsNotAContext() {
        let text = "```swift\ncode\n```j"
        let ctx = FenceLanguageCompletion.context(in: text, at: (text as NSString).length)
        XCTAssertEqual(ctx, .none)
    }

    func testMismatchedFenceInsideOpenBlockIsNotAContext() {
        let text = "```swift\n~~~\n~~~j"
        let ctx = FenceLanguageCompletion.context(in: text, at: (text as NSString).length)
        XCTAssertEqual(ctx, .none)
    }

    func testCaretInsideFenceBodyIsNotAContext() {
        let text = "```swift\nj"
        let ctx = FenceLanguageCompletion.context(in: text, at: (text as NSString).length)
        XCTAssertEqual(ctx, .none)
    }

    func testCaretBeforeEndOfLanguageIsNotAContext() {
        let text = "```js"
        let ctx = FenceLanguageCompletion.context(in: text, at: 4)
        XCTAssertEqual(ctx, .none)
    }

    func testTrailingSpaceAfterLanguageIsNotAContext() {
        let text = "```j "
        let ctx = FenceLanguageCompletion.context(in: text, at: (text as NSString).length)
        XCTAssertEqual(ctx, .none)
    }

    func testCPlusPlusPrefixIsAContext() {
        let text = "```c+"
        let ctx = FenceLanguageCompletion.context(in: text, at: (text as NSString).length)
        XCTAssertEqual((text as NSString).substring(with: ctx.range), "c+")
        XCTAssertTrue(FenceLanguageCompletion.candidates(query: "c+").contains("c++"))
    }

    func testPrefixMatchIsCaseInsensitive() {
        let lower = FenceLanguageCompletion.candidates(query: "j")
        let upper = FenceLanguageCompletion.candidates(query: "J")
        XCTAssertEqual(lower, upper)
        XCTAssertTrue(lower.contains("javascript"))
        XCTAssertTrue(lower.contains("java"))
        XCTAssertTrue(lower.contains("json"))
        XCTAssertFalse(lower.contains("python"))
    }

    func testUnknownQueryReturnsNoCandidates() {
        XCTAssertEqual(FenceLanguageCompletion.candidates(query: "my-custom-lang"), [])
    }

    func testJsPrefixIncludesJs() {
        let matches = FenceLanguageCompletion.candidates(query: "js")
        XCTAssertTrue(matches.contains("js"))
        XCTAssertTrue(matches.allSatisfy { $0.lowercased().hasPrefix("js") })
    }
}

final class FenceLanguageCompletionFlagTests: XCTestCase {
    func testFenceLanguageCompletionDefaultsOn() {
        XCTAssertTrue(MarkdownEditingFeature.fenceLanguageCompletion.defaultEnabled)
    }
}

@MainActor
final class FenceLanguageCompletionTextViewTests: XCTestCase {
    func testTypingAfterFenceOffersCompletions() {
        let harness = ShortcutHarness("")
        let view = harness.textView
        view.setSelectedRange(NSRange(location: 0, length: 0))
        view.insertText("`", replacementRange: view.selectedRange())
        view.insertText("`", replacementRange: view.selectedRange())
        view.insertText("`", replacementRange: view.selectedRange())
        view.insertText("j", replacementRange: view.selectedRange())

        let range = view.rangeForUserCompletion
        XCTAssertEqual((view.string as NSString).substring(with: range), "j")
        var index = 0
        let offered = view.completions(forPartialWordRange: range, indexOfSelectedItem: &index) ?? []
        XCTAssertTrue(offered.contains("javascript"))
    }

    func testFlagOffDoesNotOfferFenceCompletions() {
        let harness = ShortcutHarness("")
        let view = harness.textView
        view.markdownConfiguration.set(.fenceLanguageCompletion, enabled: false)
        view.setSelectedRange(NSRange(location: 0, length: 0))
        view.insertText("`", replacementRange: view.selectedRange())
        view.insertText("`", replacementRange: view.selectedRange())
        view.insertText("`", replacementRange: view.selectedRange())
        view.insertText("j", replacementRange: view.selectedRange())

        XCTAssertEqual(view.string, "```j")
        XCTAssertEqual(view.rangeForUserCompletion.location, NSNotFound)
        XCTAssertNil(view.markdownController.completions(forPartialWordRange: NSRange(location: 3, length: 1)))
    }

    func testCustomLanguageKeepsEveryTypedCharacter() {
        let harness = ShortcutHarness("")
        let view = harness.textView
        view.setSelectedRange(NSRange(location: 0, length: 0))
        for character in ["`", "`", "`", "m", "y", "-", "c", "u", "s", "t", "o", "m"] {
            view.insertText(character, replacementRange: view.selectedRange())
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
        }
        XCTAssertEqual(view.string, "```my-custom")
    }

    func testChoosingACompletionInsertsTheIdentifier() {
        let harness = ShortcutHarness("```j")
        let view = harness.textView
        view.setSelectedRange(NSRange(location: 4, length: 0))
        let range = view.rangeForUserCompletion
        view.insertCompletion(
            "javascript",
            forPartialWordRange: range,
            movement: NSReturnTextMovement,
            isFinal: true
        )
        XCTAssertEqual(view.string, "```javascript")
        XCTAssertEqual(view.selectedRange(), NSRange(location: 13, length: 0))
    }

    func testBackspaceLeavesDeletedCharactersDeleted() {
        let harness = ShortcutHarness("```j")
        let view = harness.textView
        harness.window.makeKeyAndOrderFront(nil)
        view.window?.makeFirstResponder(view)
        view.setSelectedRange(NSRange(location: 4, length: 0))
        view.complete(nil)
        view.deleteBackward(nil)
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
        XCTAssertEqual(view.string, "```")
    }
}
