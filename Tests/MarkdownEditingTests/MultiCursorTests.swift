import XCTest
@testable import MarkdownEditing

final class MultiCursorTests: XCTestCase {
    func testMultipleCursorsDefaultsOn() {
        XCTAssertTrue(MarkdownEditingFeature.multipleCursors.defaultEnabled)
    }
}
