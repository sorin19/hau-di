import XCTest
@testable import HauDiCore

/// The text around the cursor: read from the field, then cut to the number of words chosen for each side.
final class CursorTextTests: XCTestCase {
    func testSplitAtTheCursor() {
        let text = "Unu doi trei"
        let middle = CursorText.split(text, location: 4, before: 100, after: 100)
        XCTAssertEqual(middle.before, "Unu ")
        XCTAssertEqual(middle.after, "doi trei")
        // Only as much as asked for, on each side.
        let near = CursorText.split(text, location: 4, before: 1, after: 1)
        XCTAssertEqual(near.before, " ")
        XCTAssertEqual(near.after, "d")
        let end = CursorText.split(text, location: 12, before: 4, after: 4)
        XCTAssertEqual(end.before, "trei")
        XCTAssertEqual(end.after, "")
    }

    func testSelectionIsReplaced() {
        let around = CursorText.split("Vin luni la pranz", location: 4, length: 4, before: 100, after: 100)
        XCTAssertEqual(around.before, "Vin ")
        XCTAssertEqual(around.after, " la pranz")
    }

    func testPositionsOutsideTheText() {
        XCTAssertEqual(CursorText.split("abc", location: 50, length: 9, before: 10, after: 10).before, "abc")
        XCTAssertEqual(CursorText.split("abc", location: 2, length: 50, before: 10, after: 10).after, "")
        XCTAssertEqual(CursorText.split("abc", location: -1, length: -1, before: 10, after: 10).after, "abc")
        XCTAssertEqual(CursorText.split("", location: 0, before: 10, after: 10).before, "")
    }

    func testCharactersStayWhole() {
        // The positions count UTF-16 units; an emoji takes several and is never split.
        let text = "Da 👍🏽 ok"
        let cursor = ("Da 👍🏽" as NSString).length
        XCTAssertEqual(CursorText.split(text, location: cursor, before: 1, after: 1).before, "👍🏽")
        XCTAssertEqual(CursorText.split(text, location: 3, before: 1, after: 1).after, "👍🏽")
    }

    func testLengths() {
        // Both ends of each slider fall on a tick.
        for range in [ContextLength.before, ContextLength.after] {
            XCTAssertEqual(range.lowerBound, 0)
            XCTAssertEqual(range.upperBound % ContextLength.step, 0)
        }
        let none = ContextLength(words: 0)
        XCTAssertEqual(none.charactersToRead, 0)
        XCTAssertEqual(none.last(of: "unu doi"), "")
        XCTAssertEqual(none.first(of: "unu doi"), "")
        XCTAssertGreaterThan(ContextLength(words: 25).charactersToRead, ContextLength(words: 25).maxCharacters)
    }

    func testCutAtWholeWords() {
        let words = (1...100).map { "c\($0)" }
        let text = words.joined(separator: " ")
        XCTAssertEqual(ContextLength(words: 25).last(of: text), words.suffix(25).joined(separator: " "))
        XCTAssertEqual(ContextLength(words: 25).first(of: text), words.prefix(25).joined(separator: " "))
        // Shorter texts stay whole, with their line breaks and the space next to the cursor.
        XCTAssertEqual(ContextLength(words: 25).last(of: "Lista:\n- mere\n- "), "Lista:\n- mere\n- ")
        XCTAssertEqual(ContextLength(words: 25).first(of: "\n- pere\n"), "\n- pere")
        XCTAssertEqual(ContextLength(words: 25).last(of: " \n "), "")
    }

    func testLongWordsAreLimitedByCharacters() {
        let limit = ContextLength(words: 25).maxCharacters
        // Words of 30 characters: fewer than 25 of them fit, and the one at the limit isn't cut in two.
        let long = Array(repeating: String(repeating: "x", count: 30), count: 40).joined(separator: " ")
        for kept in [ContextLength(words: 25).last(of: long), ContextLength(words: 25).first(of: long)] {
            XCTAssertLessThanOrEqual(kept.count, limit)
            XCTAssertEqual(Set(kept.split(separator: " ").map(\.count)), [30])
        }
        // A single endless link: cut by characters, on the side away from the cursor.
        let link = String(repeating: "a", count: 1_000) + "END"
        XCTAssertEqual(ContextLength(words: 25).last(of: link).count, limit)
        XCTAssertTrue(ContextLength(words: 25).last(of: link).hasSuffix("aEND"))
        XCTAssertEqual(ContextLength(words: 25).first(of: link), String(repeating: "a", count: limit))
    }
}
