import Foundation
import XCTest
@testable import HauDiCore

/// The strip of the window shown at full size while a text waits.
final class ZoomRegionTests: XCTestCase {
    let window = CGSize(width: 1200, height: 800)

    func testAroundTheCursor() {
        // The cursor at three quarters of the strip's width, in the middle of its height.
        let caret = CGRect(x: 600, y: 400, width: 1, height: 16)
        let region = ZoomRegion.region(window: window, caret: caret, field: nil)
        XCTAssertEqual(region.size, ZoomRegion.size)
        XCTAssertEqual(region.minX, 600.5 - 390, accuracy: 0.01)
        XCTAssertEqual(region.midY, 408, accuracy: 0.01)
    }

    func testKeptInsideTheWindow() {
        let corner = ZoomRegion.region(window: window, caret: CGRect(x: 5, y: 790, width: 1, height: 8), field: nil)
        XCTAssertEqual(corner.origin, CGPoint(x: 0, y: 640))
        let small = ZoomRegion.region(window: CGSize(width: 300, height: 100), caret: nil, field: nil)
        XCTAssertEqual(small, CGRect(x: 0, y: 0, width: 300, height: 100), "never larger than the window")
    }

    func testWithoutACursor() {
        // A small field: centered on it.
        let field = CGRect(x: 100, y: 300, width: 400, height: 60)
        let around = ZoomRegion.region(window: window, caret: nil, field: field)
        XCTAssertEqual(around.midX, field.midX, accuracy: 0.01)
        XCTAssertEqual(around.midY, field.midY, accuracy: 0.01)
        // A cursor outside the window or without height doesn't count.
        let ignored = ZoomRegion.region(window: window, caret: CGRect(x: 5000, y: 10, width: 1, height: 16), field: field)
        XCTAssertEqual(ignored, around)
        // Terminal: the field is the whole tab, so its bottom left, where the prompt is.
        let tab = CGRect(x: 0, y: 28, width: 1200, height: 772)
        XCTAssertEqual(ZoomRegion.region(window: window, caret: nil, field: tab), CGRect(x: 0, y: 640, width: 520, height: 160))
        // Nothing known: the window's bottom left.
        XCTAssertEqual(ZoomRegion.region(window: window, caret: nil, field: nil), CGRect(x: 0, y: 640, width: 520, height: 160))
    }

    func testUnitRect() {
        let unit = ZoomRegion.unit(CGRect(x: 300, y: 200, width: 600, height: 400),
                                   in: CGRect(x: 0, y: 0, width: 1200, height: 800))
        XCTAssertEqual(unit, CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5))
        XCTAssertEqual(ZoomRegion.unit(.zero, in: .zero), .zero)
    }
}
