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
            | a    | bb    |
            | :--- | :---: | ---: |
            | ccc  | d     |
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
            "| a   | b   |\n| --- | --- |\n|     |‸     |"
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

    func testReturnOnTheLastRowInsertsARow() {
        XCTAssertEqual(
            pressReturn("| a | b |\n| --- | --- |\n| ‸one | two |"),
            "| a   | b   |\n| --- | --- |\n| one | two |\n|‸     |     |"
        )
    }

    func testReturnOnAnEmptyLastRowLeavesTheTable() {
        XCTAssertEqual(
            pressReturn("| a | b |\n| --- | --- |\n| ‸ | |\nnext"),
            "| a   | b   |\n| --- | --- |\n‸\nnext"
        )
        XCTAssertEqual(
            pressReturn("| a | b |\n| --- | --- |\n| ‸ | |\n\nnext"),
            "| a   | b   |\n| --- | --- |\n‸\nnext"
        )
        XCTAssertEqual(
            pressReturn("| a | b |\n| --- | --- |\n| ‸ | |"),
            "| a   | b   |\n| --- | --- |\n‸"
        )
    }

    func testReturnOnAnEmptyMiddleRowMovesDown() {
        XCTAssertEqual(
            pressReturn("| a | b |\n| --- | --- |\n| ‸ | |\n| one | two |"),
            "| a   | b   |\n| --- | --- |\n|     |     |\n| ‸one | two |"
        )
    }

    func testReturnOnAnEmptyHeaderStillGrowsTheTable() {
        XCTAssertEqual(
            pressReturn("| ‸ | |"),
            "|     |     |\n| --- | --- |\n|‸     |     |"
        )
        XCTAssertEqual(
            pressReturn("| ‸ | |\n| --- | --- |"),
            "|     |     |\n| --- | --- |\n|‸     |     |"
        )
    }

    func testReturnOnAnEmptyRowUnderASeparatorLeavesTheTable() {
        XCTAssertEqual(
            pressReturn("| --- | --- |\n| ‸ | |"),
            "| --- | --- |\n‸"
        )
    }

    func testReturnOnTheSeparatorMovesToTheBody() {
        XCTAssertEqual(
            pressReturn("| a | b |\n| --‸- | --- |\n| one | two |"),
            "| a   | b   |\n| --- | --- |\n| ‸one | two |"
        )
    }

    func testCommandReturnUsesTheLastCell() {
        let (text, range) = parse("| ‸a | b |\n| --- | --- |\n| one | two |")
        let edit = TableEditing.commandReturn(in: EditingContext(text: text, selectedRange: range))
        XCTAssertEqual(
            render(edit, text),
            "| a   | b   |\n| --- | --- |\n| one | ‸two |"
        )
    }

    func testCommandReturnOutsideATableIsNil() {
        let edit = TableEditing.commandReturn(
            in: EditingContext(text: "plain", selectedRange: NSRange(location: 5, length: 0))
        )
        XCTAssertNil(edit)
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
    func testFlagOnStillContinuesAList() {
        let (controller, textView) = controller("- item", caret: 6, tableEditing: true)
        XCTAssertTrue(controller.handleNewline())
        XCTAssertEqual(textView.string, "- item\n- ")

        let (tabController, tabView) = self.controller("- item", caret: 6, tableEditing: true)
        XCTAssertTrue(tabController.handleTab(backtab: false))
        XCTAssertTrue(tabView.string.contains("- item"))
        XCTAssertNotEqual(tabView.string, "- item")
    }
}
