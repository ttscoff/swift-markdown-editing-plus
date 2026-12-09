import XCTest
@testable import MarkdownEditing

final class ImageDropTests: XCTestCase {
    func testSameDirectoryUsesTheFilename() {
        let document = URL(fileURLWithPath: "/tmp/notes/post.md")
        let image = URL(fileURLWithPath: "/tmp/notes/photo.jpg")
        XCTAssertEqual(
            ImageDrop.markdown(for: [image], relativeTo: document),
            "![photo](photo.jpg)"
        )
    }

    func testSubdirectoryKeepsTheRelativeFolder() {
        let document = URL(fileURLWithPath: "/tmp/notes/post.md")
        let image = URL(fileURLWithPath: "/tmp/notes/images/photo.jpg")
        XCTAssertEqual(
            ImageDrop.markdown(for: [image], relativeTo: document),
            "![photo](images/photo.jpg)"
        )
    }

    func testParentDirectoryUsesDotDot() {
        let document = URL(fileURLWithPath: "/tmp/notes/post.md")
        let image = URL(fileURLWithPath: "/tmp/photo.jpg")
        XCTAssertEqual(
            ImageDrop.markdown(for: [image], relativeTo: document),
            "![photo](../photo.jpg)"
        )
    }

    func testNilDocumentUsesAbsolutePath() {
        let image = URL(fileURLWithPath: "/tmp/notes/photo.jpg").standardizedFileURL
        XCTAssertEqual(
            ImageDrop.markdown(for: [image], relativeTo: nil),
            "![photo](\(image.path))"
        )
    }

    func testSpaceInThePathIsWrapped() {
        let document = URL(fileURLWithPath: "/tmp/notes/post.md")
        let image = URL(fileURLWithPath: "/tmp/notes/my photo.jpg")
        XCTAssertEqual(
            ImageDrop.markdown(for: [image], relativeTo: document),
            "![my photo](<my photo.jpg>)"
        )
    }

    func testAltDropsOnlyTheLastExtension() {
        let document = URL(fileURLWithPath: "/tmp/notes/post.md")
        let image = URL(fileURLWithPath: "/tmp/notes/my.photo.jpg")
        XCTAssertEqual(
            ImageDrop.markdown(for: [image], relativeTo: document),
            "![my.photo](my.photo.jpg)"
        )
    }

    func testBracketInAltIsEscaped() {
        let document = URL(fileURLWithPath: "/tmp/notes/post.md")
        let image = URL(fileURLWithPath: "/tmp/notes/a]b.jpg")
        XCTAssertEqual(
            ImageDrop.markdown(for: [image], relativeTo: document),
            "![a\\]b](a]b.jpg)"
        )
    }

    func testNonImageIsOmitted() {
        let document = URL(fileURLWithPath: "/tmp/notes/post.md")
        let text = URL(fileURLWithPath: "/tmp/notes/notes.txt")
        let image = URL(fileURLWithPath: "/tmp/notes/photo.png")
        XCTAssertEqual(
            ImageDrop.markdown(for: [text, image], relativeTo: document),
            "![photo](photo.png)"
        )
    }

    func testTwoImagesAreTwoLines() {
        let document = URL(fileURLWithPath: "/tmp/notes/post.md")
        let first = URL(fileURLWithPath: "/tmp/notes/a.jpg")
        let second = URL(fileURLWithPath: "/tmp/notes/b.png")
        XCTAssertEqual(
            ImageDrop.markdown(for: [first, second], relativeTo: document),
            "![a](a.jpg)\n![b](b.png)"
        )
    }

    func testNoImagesReturnsNil() {
        let document = URL(fileURLWithPath: "/tmp/notes/post.md")
        XCTAssertNil(ImageDrop.markdown(for: [], relativeTo: document))
        let text = URL(fileURLWithPath: "/tmp/notes/notes.txt")
        XCTAssertNil(ImageDrop.markdown(for: [text], relativeTo: document))
    }

    func testSVGIsAnImage() {
        let document = URL(fileURLWithPath: "/tmp/notes/post.md")
        let image = URL(fileURLWithPath: "/tmp/notes/icon.svg")
        XCTAssertEqual(
            ImageDrop.markdown(for: [image], relativeTo: document),
            "![icon](icon.svg)"
        )
    }
}
