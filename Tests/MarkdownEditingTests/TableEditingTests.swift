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
}
