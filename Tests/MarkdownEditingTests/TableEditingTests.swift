import AppKit
import XCTest
@testable import MarkdownEditing

final class TableEditingTests: XCTestCase {
    func testTableEditingDefaultsOff() {
        XCTAssertFalse(MarkdownEditingFeature.tableEditing.defaultEnabled)
        XCTAssertTrue(MarkdownEditingFeature.allCases.contains(.tableEditing))
    }

    func testTypingDefaultsLeaveTableEditingOff() {
        let config = MarkdownEditingConfiguration()
        config.enableAllTypingDefaults()
        XCTAssertFalse(config.isEnabled(.tableEditing))
        config.enableAllFeatures()
        XCTAssertTrue(config.isEnabled(.tableEditing))
    }

    func testFormatPadsColumnsAndKeepsColons() {
        let rows = [
            TableLayout.outerRow("| a | bb |")!,
            TableLayout.outerRow("|:---|:---:|---:|")!,
            TableLayout.outerRow("| ccc | d |")!
        ]
        XCTAssertEqual(
            TableLayout.format(rows),
            """
            | a    |  bb   |
            | :--- | :---: | ---: |
            | ccc  |   d   |
            """
        )
    }

    func testFormatKeepsIndentAndEscapedPipes() {
        let row = TableLayout.outerRow("  | a \\| b | c |")!
        XCTAssertEqual(row.indent, "  ")
        XCTAssertEqual(row.cells.map(\.content), ["a \\| b", "c"])
        XCTAssertEqual(TableLayout.format([row]), "  | a \\| b | c |")
    }

    func testFormatKeepsEmojiInOneCell() {
        let row = TableLayout.outerRow("| \u{1F600} | b |")!
        XCTAssertEqual(row.cells.map(\.content), ["\u{1F600}", "b"])
        XCTAssertEqual(TableLayout.format([row]), "| \u{1F600} | b |")

        let ctx = EditingContext(
            text: "|\u{1F600}|b|",
            selectedRange: NSRange(location: 0, length: 0)
        )
        XCTAssertEqual(
            CleanupCommands.cleanupTables(in: ctx)?.replacement,
            "| \u{1F600} | b |"
        )
    }

    func testOuterRowRejectsLoosePipes() {
        XCTAssertNil(TableLayout.outerRow("red | green | blue"))
        XCTAssertNil(TableLayout.outerRow("> | a | b |"))
        XCTAssertNil(TableLayout.outerRow("|"))
    }

    func testCleanupPadsCellsToTheAlignmentRow() {
        let ctx = EditingContext(
            text: "| item | price |\n| --- | ---: |\n| milk | 2 |\n| bread | 12 |",
            selectedRange: NSRange(location: 0, length: 0)
        )
        XCTAssertEqual(
            CleanupCommands.cleanupTables(in: ctx)?.replacement,
            """
            | item  | price |
            | ----- | ----: |
            | milk  |     2 |
            | bread |    12 |
            """
        )
    }

    func testCleanupStillAlignsAndKeepsColons() {
        let loose = EditingContext(
            text: "| a | bb |\n| - | - |\n| ccc | d |",
            selectedRange: NSRange(location: 0, length: 0)
        )
        let aligned = CleanupCommands.cleanupTables(in: loose)
        XCTAssertTrue(aligned?.replacement.contains("| a   |") == true)

        let colons = EditingContext(
            text: "|:---|:---:|---:|",
            selectedRange: NSRange(location: 0, length: 0)
        )
        XCTAssertEqual(
            CleanupCommands.cleanupTables(in: colons)?.replacement,
            "| :--- | :---: | ---: |"
        )
    }

    func testCleanupKeepsAnEscapedPipeInOneCell() {
        let ctx = EditingContext(
            text: "|a \\| b|c|",
            selectedRange: NSRange(location: 0, length: 0)
        )
        XCTAssertEqual(
            CleanupCommands.cleanupTables(in: ctx)?.replacement,
            "| a \\| b | c |"
        )
    }

    func testCleanupLeavesAnAlignedTableAlone() {
        let ctx = EditingContext(
            text: "| a   | b   |\n| --- | --- |",
            selectedRange: NSRange(location: 0, length: 0)
        )
        XCTAssertNil(CleanupCommands.cleanupTables(in: ctx))
    }

    func testRectangularizePadsAShortRow() {
        let rows = [
            TableLayout.outerRow("| a |")!,
            TableLayout.outerRow("| --- | --- |")!
        ]
        let padded = TableLayout.rectangularize(rows)
        XCTAssertEqual(padded[0].cells.count, 2)
        XCTAssertEqual(padded[0].cells[1].content, "")
        XCTAssertNotNil(padded[1].cells[1].separator)
    }

    private func parse(_ marked: String, file: StaticString = #filePath, line: UInt = #line) -> (String, NSRange) {
        let ns = marked as NSString
        let marker = ns.range(of: "‸")
        XCTAssertNotEqual(marker.location, NSNotFound, file: file, line: line)
        let text = ns.replacingCharacters(in: marker, with: "")
        return (text, NSRange(location: marker.location, length: 0))
    }

    private func render(_ edit: TextEdit?, _ text: String) -> String {
        guard let edit else { return "NIL" }
        let replaced = (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement) as NSString
        return replaced.replacingCharacters(
            in: NSRange(location: edit.selectedRange.location, length: 0),
            with: "‸"
        )
    }

    private func tab(_ marked: String, backtab: Bool = false) -> String {
        let (text, range) = parse(marked)
        let edit = TableEditing.tab(
            in: EditingContext(text: text, selectedRange: range),
            backtab: backtab
        )
        return render(edit, text)
    }

    func testTabDeclinesOutsideATable() {
        XCTAssertEqual(tab("Pick one: red | green | blue‸"), "NIL")
        XCTAssertEqual(tab("name | color‸\n--- | ---\nred | blue"), "NIL")
        XCTAssertEqual(tab("> | a | ‸b |"), "NIL")
        XCTAssertEqual(tab(" ‸ | a | b |"), "NIL")
        let fence = String(repeating: "`", count: 3)
        XCTAssertEqual(tab(fence + "\n| a | ‸b |\n" + fence), "NIL")
    }

    func testTabMovesToTheNextCell() {
        XCTAssertEqual(tab("| a‸a | b |"), "| aa | ‸b |")
    }

    func testTabSkipsAnEscapedPipe() {
        XCTAssertEqual(tab("| a \\| ‸b | c |"), "| a \\| b | ‸c |")
    }

    func testTabFromTheOpeningPipeMovesToTheNextCell() {
        XCTAssertEqual(tab("|‸ a | b |"), "| a | ‸b |")
    }

    func testTabFromASelectionInsideOneCellMoves() {
        let text = "| aa | b |"
        let edit = TableEditing.tab(
            in: EditingContext(text: text, selectedRange: NSRange(location: 2, length: 2)),
            backtab: false
        )
        XCTAssertEqual(render(edit, text), "| aa | ‸b |")
        XCTAssertTrue(edit?.replacement.contains("aa") == true)
    }

    func testSelectionAcrossAPipeDeclines() {
        let text = "| aa | b |"
        let edit = TableEditing.tab(
            in: EditingContext(text: text, selectedRange: NSRange(location: 2, length: 5)),
            backtab: false
        )
        XCTAssertNil(edit)
    }

    func testSelectionEndingOnTheInteriorPipeDeclines() {
        let text = "| aa | b |"
        let edit = TableEditing.tab(
            in: EditingContext(text: text, selectedRange: NSRange(location: 2, length: 4)),
            backtab: false
        )
        XCTAssertNil(edit)
    }

    func testTabOnAnAlignedTableOnlyMovesTheCaret() {
        let marked = "| a‸   | b   |\n| --- | --- |"
        let (text, range) = parse(marked)
        let edit = TableEditing.tab(
            in: EditingContext(text: text, selectedRange: range),
            backtab: false
        )
        XCTAssertEqual(edit?.replacement, "")
        XCTAssertEqual(edit?.range.length, 0)
        XCTAssertEqual(render(edit, text), "| a   | ‸b   |\n| --- | --- |")
    }

    func testShiftTabMovesToThePreviousCell() {
        XCTAssertEqual(
            tab("| aa | ‸b |", backtab: true),
            "| ‸aa | b |"
        )
    }

    func testTabOnAnOpeningPipeStartsTheRow() {
        XCTAssertEqual(tab("| word‸"), "| word |‸  |")
        XCTAssertEqual(tab("| word |‸  |"), "| word |  |‸  |")
        XCTAssertEqual(tab("  | word‸"), "  | word |‸  |")
        XCTAssertEqual(tab("| word‸\nnext"), "| word |‸  |\nnext")
    }

    func testTabOnAnOpeningPipeWithoutAWordDoesNothing() {
        XCTAssertEqual(tab("|‸"), "NIL")
        XCTAssertEqual(tab("|   ‸"), "NIL")
        XCTAssertEqual(tab("hello | word‸"), "NIL")
        XCTAssertEqual(tab("| word‸", backtab: true), "NIL")
        let fence = String(repeating: "`", count: 3)
        XCTAssertEqual(tab(fence + "\n| word‸\n" + fence), "NIL")
    }

    func testTabOnTheLastCellAddsAColumn() {
        XCTAssertEqual(
            tab("| a | ‸b |\n| --- | --- |\n| c | d |"),
            "| a   | b   |‸     |\n| --- | --- | --- |\n| c   | d   |     |"
        )
    }

    func testShiftTabOnTheFirstCellKeepsTheColumn() {
        let (text, range) = parse("| ‸a   | b   |\n| --- | --- |")
        let edit = TableEditing.tab(
            in: EditingContext(text: text, selectedRange: range),
            backtab: true
        )
        XCTAssertNotNil(edit)
        XCTAssertEqual(edit?.replacement, "")
        XCTAssertEqual(edit?.range.length, 0)
        XCTAssertEqual(edit?.selectedRange, range)
        XCTAssertEqual(render(edit, text), "| ‸a   | b   |\n| --- | --- |")
    }

    func testShiftTabInTheMiddleOfTheFirstCellKeepsTheOffset() {
        XCTAssertEqual(
            tab("| a‸a | b |", backtab: true),
            "| a‸a | b |"
        )
    }

    func testShortSeparatorRowGainsADashCell() {
        XCTAssertEqual(
            tab("| aa | ‸b |\n| --- |"),
            "| aa  | b   |‸     |\n| --- | --- | --- |"
        )
    }

    func testLiveEditKeepsIndent() {
        XCTAssertEqual(
            tab("  | a‸a | b |"),
            "  | aa | ‸b |"
        )
    }

    private func pressReturn(_ marked: String) -> String {
        let (text, range) = parse(marked)
        let edit = TableEditing.newline(in: EditingContext(text: text, selectedRange: range))
        return render(edit, text)
    }

    func testReturnOnTheFirstRowInsertsTheAlignmentRow() {
        XCTAssertEqual(
            pressReturn("| ‸a | b |"),
            "| a   | b   |\n| --- | --- |\n|‸     |     |"
        )
        XCTAssertEqual(
            pressReturn("| a | ‸b |"),
            "| a   | b   |\n| --- | --- |\n|‸     |     |"
        )
    }

    func testReturnOnAHeaderMovesIntoTheBody() {
        XCTAssertEqual(
            pressReturn("| ‸a | b |\n| --- | --- |\n| one | two |"),
            "| a   | b   |\n| --- | --- |\n| ‸one | two |"
        )
    }

    func testReturnInsertsAMissingSeparatorWithoutANewBody() {
        XCTAssertEqual(
            pressReturn("| ‸a | b |\n| one | two |"),
            "| a   | b   |\n| --- | --- |\n| ‸one | two |"
        )
    }

    func testReturnFromALaterCellLandsInTheFirstCell() {
        XCTAssertEqual(
            pressReturn("| a | b |\n| --- | --- |\n| one | ‸two |\n| three | four |"),
            "| a     | b    |\n| ----- | ---- |\n| one   | two  |\n| ‸three | four |"
        )
        XCTAssertEqual(
            pressReturn("| a | b |\n| --- | --- |\n| one | ‸two |"),
            "| a   | b   |\n| --- | --- |\n| one | two |\n|‸     |     |"
        )
    }

    func testReturnOnTheLastRowInsertsARow() {
        XCTAssertEqual(
            pressReturn("| a | b |\n| --- | --- |\n| ‸one | two |"),
            "| a   | b   |\n| --- | --- |\n| one | two |\n|‸     |     |"
        )
    }

    func testReturnOnAWhitespaceRowStaysOnThatRow() {
        XCTAssertEqual(
            pressReturn("| a | b |\n| --- | --- |\n| ‸ | |\nnext"),
            "| a   | b   |\n| --- | --- |\n|‸     |     |\nnext"
        )
        XCTAssertEqual(
            pressReturn("| a | b |\n| --- | --- |\n| ‸ | |\n\nnext"),
            "| a   | b   |\n| --- | --- |\n|‸     |     |\n\nnext"
        )
        XCTAssertEqual(
            pressReturn("| a | b |\n| --- | --- |\n| ‸ | |"),
            "| a   | b   |\n| --- | --- |\n|‸     |     |"
        )
    }

    func testReturnOnAnEmptyMiddleRowStaysThere() {
        XCTAssertEqual(
            pressReturn("| a | b |\n| --- | --- |\n| ‸ | |\n| one | two |"),
            "| a   | b   |\n| --- | --- |\n|‸     |     |\n| one | two |"
        )
    }

    func testReturnOnAnEmptyHeaderStillGrowsTheTable() {
        XCTAssertEqual(
            pressReturn("| ‸ | |"),
            "|     |     |\n| --- | --- |\n|‸     |     |"
        )
        XCTAssertEqual(
            pressReturn("| ‸ | |\n| --- | --- |"),
            "|‸     |     |\n| --- | --- |"
        )
    }

    func testReturnOnAnEmptyRowUnderASeparatorStaysOnThatRow() {
        XCTAssertEqual(
            pressReturn("| --- | --- |\n| ‸ | |"),
            "| --- | --- |\n|‸     |     |"
        )
    }

    func testReturnOnTheSeparatorMovesToTheBody() {
        XCTAssertEqual(
            pressReturn("| a | b |\n| --‸- | --- |\n| one | two |"),
            "| a   | b   |\n| --- | --- |\n| ‸one | two |"
        )
        XCTAssertEqual(
            pressReturn("| a | b |\n| --- | --‸- |\n| one | two |"),
            "| a   | b   |\n| --- | --- |\n| ‸one | two |"
        )
    }

    func testCommandReturnInsertsARowBelowAndShiftsTheNextRow() {
        let below = commandReturn("| a | b |\n| --- | --- |\n| ‸one | two |\n| three | four |", above: false)
        XCTAssertEqual(
            below,
            """
            | a     | b    |
            | ----- | ---- |
            | one   | two  |
            |‸       |      |
            | three | four |
            """
        )
        let fromHeader = commandReturn("| ‸a | b |\n| --- | --- |\n| one | two |", above: false)
        XCTAssertEqual(
            fromHeader,
            """
            | a   | b   |
            | --- | --- |
            |‸     |     |
            | one | two |
            """
        )
    }

    func testShiftCommandReturnInsertsARowAbove() {
        let aboveBody = commandReturn("| a | b |\n| --- | --- |\n| ‸one | two |\n| three | four |", above: true)
        XCTAssertEqual(
            aboveBody,
            """
            | a     | b    |
            | ----- | ---- |
            |‸       |      |
            | one   | two  |
            | three | four |
            """
        )
        let atEndOfRow = commandReturn("| a | b |\n| --- | --- |\n| one | two |‸", above: true)
        XCTAssertEqual(
            atEndOfRow,
            """
            | a   | b   |
            | --- | --- |
            |‸     |     |
            | one | two |
            """
        )

        let aboveHeader = commandReturn("| ‸a | b |\n| --- | --- |\n| one | two |", above: true)
        XCTAssertEqual(
            aboveHeader,
            """
            |‸     |     |
            | --- | --- |
            | a   | b   |
            | one | two |
            """
        )
    }

    private func returnKey(shift: Bool) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: shift ? [.shift, .command] : .command,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "\r",
            charactersIgnoringModifiers: "\r",
            isARepeat: false,
            keyCode: 36
        )!
    }

    private func commandReturn(_ marked: String, above: Bool) -> String {
        let (text, range) = parse(marked)
        let edit = TableEditing.insertRow(
            in: EditingContext(text: text, selectedRange: range),
            above: above
        )
        return render(edit, text)
    }

    func testCommandReturnOutsideATableIsNil() {
        let edit = TableEditing.commandReturn(
            in: EditingContext(text: "plain", selectedRange: NSRange(location: 5, length: 0))
        )
        XCTAssertNil(edit)
    }

    func testMoveColumnRightSwapsThatColumnAndKeepsTheCaretInIt() {
        let text = "| a | b | c |\n| --- | --- | ---: |\n| 1 | 2 | 3 |"
        let caret = (text as NSString).range(of: "b").location
        let edit = TableEditing.moveColumn(
            in: EditingContext(text: text, selectedRange: NSRange(location: caret, length: 0)),
            right: true
        )
        let applied = (text as NSString).replacingCharacters(in: edit?.range ?? NSRange(), with: edit?.replacement ?? "")
        XCTAssertEqual(
            applied,
            """
            | a   |    c | b   |
            | --- | ---: | --- |
            | 1   |    3 | 2   |
            """
        )
        let caretText = (applied as NSString).substring(with: NSRange(location: edit?.selectedRange.location ?? 0, length: 1))
        XCTAssertEqual(caretText, "b")
    }

    func testMoveColumnLeftFromTheFirstColumnStaysPut() {
        let text = "| a | b |\n| --- | --- |"
        let caret = (text as NSString).range(of: "a").location
        let edit = TableEditing.moveColumn(
            in: EditingContext(text: text, selectedRange: NSRange(location: caret, length: 0)),
            right: false
        )
        XCTAssertEqual(edit?.replacement, "")
        XCTAssertEqual(edit?.selectedRange.location, caret)
    }

    func testMoveColumnOutsideATableIsNil() {
        XCTAssertNil(
            TableEditing.moveColumn(
                in: EditingContext(text: "plain", selectedRange: NSRange(location: 0, length: 0)),
                right: true
            )
        )
    }

    @MainActor
    private func controller(_ text: String, caret: Int, tableEditing: Bool) -> (MarkdownEditingController, NSTextView) {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        textView.string = text
        textView.setSelectedRange(NSRange(location: caret, length: 0))
        let controller = MarkdownEditingController()
        controller.attach(to: textView)
        controller.configuration.set(.tableEditing, enabled: tableEditing)
        return (controller, textView)
    }

    @MainActor
    func testFlagOffLeavesNewlineAndTabAlone() {
        let (controller, textView) = controller(
            "| a | b |\n| --- | --- |\n| one | two |",
            caret: ("| a | b |\n| --- | --- |\n| one | two |" as NSString).length,
            tableEditing: false
        )
        XCTAssertTrue(controller.handleNewline())
        XCTAssertTrue(textView.string.hasSuffix("|     |     |"))

        let (tabController, tabView) = self.controller("| a | b |", caret: 2, tableEditing: false)
        tabController.configuration.set(.indentOutdent, enabled: false)
        XCTAssertFalse(tabController.handleTab(backtab: false))
        XCTAssertEqual(tabView.string, "| a | b |")
    }

    @MainActor
    func testFlagOnHandlesNewlineAndTab() {
        let (controller, textView) = controller("| a | b |", caret: 2, tableEditing: true)
        XCTAssertTrue(controller.handleNewline())
        XCTAssertTrue(textView.string.contains("| --- | --- |"))
        XCTAssertGreaterThan(textView.string.components(separatedBy: "\n").count, 2)

        let (tabController, tabView) = self.controller("| a | b |", caret: 2, tableEditing: true)
        XCTAssertTrue(tabController.handleTab(backtab: false))
        XCTAssertEqual(tabView.string, "| a | b |")
        XCTAssertGreaterThan(tabView.selectedRange().location, 2)
    }

    @MainActor
    func testShiftTabOnTheFirstCellDoesNotOutdent() {
        let (controller, textView) = controller("  | a | b |", caret: 4, tableEditing: true)
        controller.configuration.set(.indentOutdent, enabled: true)
        XCTAssertTrue(controller.handleTab(backtab: true))
        XCTAssertTrue(textView.string.hasPrefix("  |"))
    }

    @MainActor
    func testInsertingACharacterDoesNotRealign() {
        let (controller, textView) = controller("| a | b |", caret: 3, tableEditing: true)
        XCTAssertFalse(controller.handleInsert("x"))
        XCTAssertEqual(textView.string, "| a | b |")
    }

    @MainActor
    func testCommandReturnInATableInsertsOnlyWhenTheFlagIsOn() {
        let source = "| a | b |\n| --- | --- |\n| one | two |\n| three | four |"
        let caret = (source as NSString).range(of: "one").location

        let (off, offView) = controller(source, caret: caret, tableEditing: false)
        XCTAssertTrue(off.handleKeyDown(returnKey(shift: false)))
        XCTAssertTrue(offView.string.hasPrefix("| a | b |\n| --- | --- |\n| one | two |\n|"))
        XCTAssertFalse(offView.string.contains("| a     |"))

        let (on, onView) = controller(source, caret: caret, tableEditing: true)
        XCTAssertTrue(on.handleKeyDown(returnKey(shift: false)))
        XCTAssertTrue(onView.string.hasPrefix("| a     | b    |\n| ----- | ---- |\n| one   | two  |\n|"))
        XCTAssertTrue(onView.string.contains("| three | four |"))
    }

    @MainActor
    func testShiftCommandReturnInATableInsertsOnlyWhenTheFlagIsOn() {
        let source = "| a | b |\n| --- | --- |\n| one | two |"
        let caret = (source as NSString).range(of: "one").location

        let (off, offView) = controller(source, caret: caret, tableEditing: false)
        XCTAssertTrue(off.handleKeyDown(returnKey(shift: true)))
        XCTAssertTrue(offView.string.contains("\n\n| one | two |"))
        XCTAssertTrue(offView.string.hasPrefix("| a | b |"))

        let (on, onView) = controller(source, caret: caret, tableEditing: true)
        XCTAssertTrue(on.handleKeyDown(returnKey(shift: true)))
        XCTAssertEqual(
            onView.string,
            "| a   | b   |\n| --- | --- |\n|     |     |\n| one | two |"
        )
    }

    @MainActor
    func testFlagOnStillContinuesAList() {
        let (controller, textView) = controller("- item", caret: 6, tableEditing: true)
        XCTAssertTrue(controller.handleNewline())
        XCTAssertEqual(textView.string, "- item\n- ")

        let (tabController, tabView) = self.controller("- item", caret: 6, tableEditing: true)
        XCTAssertTrue(tabController.handleTab(backtab: false))
        XCTAssertTrue(tabView.string.contains("- item"))
        XCTAssertNotEqual(tabView.string, "- item")
    }

    @MainActor
    func testControlCommandArrowsMoveAColumnOnlyInsideATable() {
        let source = "| a | b | c |\n| --- | --- | --- |\n| 1 | 2 | 3 |"
        let caret = (source as NSString).range(of: "b").location
        let (on, onView) = controller(source, caret: caret, tableEditing: true)
        XCTAssertTrue(on.handleKeyDown(arrow(keyCode: 124)))
        XCTAssertFalse(onView.string.contains("\t"))
        let header = onView.string.components(separatedBy: "\n")[0]
        let cells = header.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        XCTAssertEqual(cells, ["a", "c", "b"])

        let first = (source as NSString).range(of: "a").location
        let (edge, edgeView) = controller(source, caret: first, tableEditing: true)
        XCTAssertTrue(edge.handleKeyDown(arrow(keyCode: 123)))
        XCTAssertEqual(edgeView.string, source)

        let (off, offView) = controller(source, caret: caret, tableEditing: false)
        XCTAssertTrue(off.handleKeyDown(arrow(keyCode: 124)))
        XCTAssertEqual(offView.string, "| a | \tb | c |\n| --- | --- | --- |\n| 1 | 2 | 3 |")

        let (outside, outsideView) = controller("plain", caret: 0, tableEditing: true)
        XCTAssertTrue(outside.handleKeyDown(arrow(keyCode: 124)))
        XCTAssertEqual(outsideView.string, "\tplain")
    }

    private func arrow(keyCode: UInt16) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [.control, .command],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "",
            charactersIgnoringModifiers: "",
            isARepeat: false,
            keyCode: keyCode
        )!
    }
}
