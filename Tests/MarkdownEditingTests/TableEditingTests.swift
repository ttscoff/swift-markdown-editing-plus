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
}
