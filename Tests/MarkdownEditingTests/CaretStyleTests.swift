import os
import XCTest
@testable import MarkdownEditing

final class CaretStyleTests: XCTestCase {
    private let black = CaretColor(red: 0, green: 0, blue: 0, alpha: 1)
    private let pink = CaretColor(red: 1, green: 0.4, blue: 0.7, alpha: 1)

    private func layout(
        insertionX: CGFloat = 10,
        height: CGFloat = 16,
        baseline: CGFloat = 32,
        next: CGFloat? = 22,
        space: CGFloat = 8
    ) -> CaretLayout {
        CaretLayout(
            insertionX: insertionX,
            fragment: CGRect(x: 0, y: 20, width: 200, height: height),
            baseline: baseline,
            nextInsertionX: next,
            spaceWidth: space
        )
    }

    private func paint(
        _ style: CaretStyle,
        layout: CaretLayout? = nil,
        insertion: CaretColor? = nil,
        focused: Bool = true,
        blinkOn: Bool = true,
        reduceMotion: Bool = false,
        time: TimeInterval = 0
    ) -> CaretPaint {
        CaretPainter.caretPaint(
            style: style,
            layout: layout ?? self.layout(),
            insertionPointColor: insertion ?? black,
            focused: focused,
            blinkOn: blinkOn,
            reduceMotion: reduceMotion,
            time: time
        )
    }

    private func fill(_ paint: CaretPaint) -> (CGRect, CaretColor, Double)? {
        guard case let .fill(rect, color, opacity) = paint else { return nil }
        return (rect, color, opacity)
    }

    func testDefaultStyleAsksAppKitToDraw() {
        XCTAssertEqual(paint(CaretStyle()), .appKit)
        XCTAssertEqual(paint(CaretStyle(), focused: false), .appKit)
    }

    func testSystemShapeWithAColorIsAOnePointBar() {
        let paint = paint(CaretStyle(shape: .system, color: pink))
        let filled = fill(paint)
        XCTAssertEqual(filled?.0, CGRect(x: 10, y: 20, width: 1, height: 16))
        XCTAssertEqual(filled?.1, pink)
        XCTAssertEqual(filled?.2 ?? -1, 1, accuracy: 0.000_001)
    }

    func testBarMatchesTheLineFragment() {
        let filled = fill(paint(CaretStyle(shape: .bar)))
        XCTAssertEqual(filled?.0, CGRect(x: 10, y: 20, width: 1, height: 16))
        XCTAssertEqual(filled?.2 ?? -1, 1, accuracy: 0.000_001)
    }

    func testUnderlineSitsOnTheBaseline() {
        let filled = fill(paint(CaretStyle(shape: .underline)))
        XCTAssertEqual(filled?.0, CGRect(x: 10, y: 31, width: 12, height: 1))
    }

    func testMissingNextInsertionUsesTheSpaceWidth() {
        let filled = fill(paint(
            CaretStyle(shape: .block),
            layout: layout(next: nil, space: 8)
        ))
        XCTAssertEqual(filled?.0, CGRect(x: 10, y: 20, width: 8, height: 16))
    }

    func testNarrowSpanIsAtLeastOnePoint() {
        let filled = fill(paint(
            CaretStyle(shape: .block),
            layout: layout(next: 10.2, space: 0.2)
        ))
        XCTAssertEqual(filled?.0.width ?? 0, 1, accuracy: 0.000_001)
    }

    func testHalfBlockAndBlock() {
        let half = fill(paint(CaretStyle(shape: .halfBlock)))
        let block = fill(paint(CaretStyle(shape: .block)))
        XCTAssertEqual(half?.0, CGRect(x: 10, y: 20, width: 6, height: 16))
        XCTAssertEqual(block?.0, CGRect(x: 10, y: 20, width: 12, height: 16))
        XCTAssertEqual(half?.2 ?? -1, 0.5, accuracy: 0.000_001)
        XCTAssertEqual(block?.2 ?? -1, 0.5, accuracy: 0.000_001)
    }

    func testNilColorUsesTheInsertionPointColor() {
        XCTAssertEqual(fill(paint(CaretStyle(shape: .bar)))?.1, black)
        XCTAssertEqual(fill(paint(CaretStyle(shape: .bar, color: pink)))?.1, pink)
    }

    func testBlinkOffDrawsNothingAndSteadyIgnoresBlink() {
        XCTAssertEqual(paint(CaretStyle(shape: .bar), blinkOn: false), .none)
        let steady = fill(paint(CaretStyle(shape: .bar, motion: .steady), blinkOn: false))
        XCTAssertEqual(steady?.2 ?? -1, 1, accuracy: 0.000_001)
    }

    func testPulsePeaksAndDips() {
        let peak = fill(paint(CaretStyle(shape: .bar, motion: .pulse), time: 0))
        let dip = fill(paint(CaretStyle(shape: .bar, motion: .pulse), time: 0.5))
        let blockDip = fill(paint(CaretStyle(shape: .block, motion: .pulse), time: 0.5))
        XCTAssertEqual(peak?.2 ?? -1, 1, accuracy: 0.000_001)
        XCTAssertEqual(dip?.2 ?? -1, 0.45, accuracy: 0.000_001)
        XCTAssertEqual(blockDip?.2 ?? -1, 0.225, accuracy: 0.000_001)
    }

    func testReduceMotionKeepsPulseAtRest() {
        let paint = fill(paint(
            CaretStyle(shape: .block, motion: .pulse),
            reduceMotion: true,
            time: 0.5
        ))
        XCTAssertEqual(paint?.2 ?? -1, 0.5, accuracy: 0.000_001)
    }

    func testUnfocusedCustomCaretDrawsNothing() {
        XCTAssertEqual(paint(CaretStyle(shape: .block), focused: false), .none)
        XCTAssertEqual(
            paint(CaretStyle(shape: .block, motion: .steady), focused: false, blinkOn: false),
            .none
        )
    }

    func testSpanRunningLeftHasAPositiveWidth() {
        let sample = layout(insertionX: 20, next: 8)
        let block = fill(paint(CaretStyle(shape: .block), layout: sample))
        let half = fill(paint(CaretStyle(shape: .halfBlock), layout: sample))
        XCTAssertEqual(block?.0, CGRect(x: 8, y: 20, width: 12, height: 16))
        XCTAssertEqual(half?.0, CGRect(x: 14, y: 20, width: 6, height: 16))
    }

    func testEmptyLineFragmentDrawsNothing() {
        XCTAssertEqual(
            paint(CaretStyle(shape: .bar), layout: layout(height: 0)),
            .none
        )
    }

    func testFreshConfigurationIsTheSystemCaret() {
        let config = MarkdownEditingConfiguration()
        XCTAssertTrue(config.resolvedCaretStyle().isSystemDefault)
    }

    func testSetCaretStyleReplacesTheProvider() {
        let config = MarkdownEditingConfiguration()
        let redraws = OSAllocatedUnfairLock(initialState: 0)
        config.setCaretDisplayHandler {
            redraws.withLock { $0 += 1 }
        }
        config.bindCaretStyle { CaretStyle(shape: .block, motion: .steady) }
        XCTAssertEqual(config.resolvedCaretStyle(), CaretStyle(shape: .block, motion: .steady))
        config.setCaretStyle(CaretStyle(shape: .underline, motion: .pulse))
        XCTAssertEqual(config.resolvedCaretStyle(), CaretStyle(shape: .underline, motion: .pulse))
        XCTAssertEqual(redraws.withLock { $0 }, 2)
    }

    func testBindClearsTheFixedStyle() {
        let config = MarkdownEditingConfiguration()
        config.setCaretStyle(CaretStyle(shape: .bar, color: CaretColor(red: 1, green: 0, blue: 0)))
        config.bindCaretStyle { CaretStyle(motion: .steady) }
        XCTAssertEqual(config.resolvedCaretStyle(), CaretStyle(motion: .steady))
    }

    func testCustomColorToggle() {
        var style = CaretStyle()
        let fallback = CaretColor(red: 0.2, green: 0.3, blue: 0.4, alpha: 1)
        style = style.settingCustomColor(true, fallback: fallback)
        XCTAssertEqual(style.color, fallback)
        style.color = CaretColor(red: 1, green: 0, blue: 0, alpha: 1)
        style = style.settingCustomColor(true, fallback: fallback)
        XCTAssertEqual(style.color, CaretColor(red: 1, green: 0, blue: 0, alpha: 1))
        style = style.settingCustomColor(false, fallback: fallback)
        XCTAssertNil(style.color)
        XCTAssertEqual(style.shape, .system)
    }
}
