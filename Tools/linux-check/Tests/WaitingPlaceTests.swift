import XCTest
@testable import HauDiCore

/// Where a waiting text goes, in words: in the pill and in the hint over the menu bar icon.
final class WaitingPlaceTests: XCTestCase {
    func testTabNames() {
        // Terminal: its size at the end goes; what the program wrote in the title stays.
        XCTAssertEqual(WaitingPlace.tab(windowTitle: "✳ Pisica pe pervaz — claude — 120×40", appName: "Terminal"),
                       "✳ Pisica pe pervaz — claude")
        XCTAssertNil(WaitingPlace.tab(windowTitle: "Terminal — 80×24", appName: "Terminal"), "only the size")
        // Browsers: the app's name after the dash goes.
        XCTAssertEqual(WaitingPlace.tab(windowTitle: "Comentarii - Google Chrome", appName: "Google Chrome"),
                       "Comentarii")
        XCTAssertEqual(WaitingPlace.tab(windowTitle: "Comentarii", appName: "Safari"), "Comentarii")
        // Nothing beyond the app's name.
        XCTAssertNil(WaitingPlace.tab(windowTitle: "Notes", appName: "Notes"))
        XCTAssertNil(WaitingPlace.tab(windowTitle: "  ", appName: "TextEdit"))
        XCTAssertNil(WaitingPlace.tab(windowTitle: nil, appName: "TextEdit"))
    }

    func testHint() throws {
        let utc = try XCTUnwrap(TimeZone(identifier: "UTC"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        let deadline = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 14,
                                                                         minute: 42)))
        XCTAssertNil(WaitingPlace.hint(for: []), "nothing waits: no hint")

        // The space smart spacing added before the text, and its line breaks, don't show.
        let one = WaitingPlace.Item(app: "Terminal", tab: "✳ Pisica pe pervaz", text: " Pisica doarme pe pervaz.\nȘi visează.",
                                    deadline: deadline)
        XCTAssertEqual(WaitingPlace.hint(for: [one], timeZone: utc), """
            1 text waiting to be inserted:

            Terminal · ✳ Pisica pe pervaz
            “Pisica doarme pe pervaz. Și visează.”
            until 14:42

            It goes in when you're back in that field.
            """)

        let long = WaitingPlace.Item(app: "Safari", tab: nil, text: String(repeating: "a", count: 100), deadline: deadline,
                                     uncorrected: true)
        let hint = try XCTUnwrap(WaitingPlace.hint(for: [one, long], timeZone: utc))
        XCTAssertTrue(hint.hasPrefix("2 texts waiting to be inserted:\n"))
        XCTAssertTrue(hint.contains("\nSafari\n“" + String(repeating: "a", count: 79) + "…”\nuntil 14:42, without AI correction\n"),
                      "at most 80 characters of the text, and whether Claude saw it")
        XCTAssertTrue(hint.hasSuffix("\nEach goes in when you're back in its field."))

        // The panel with pictures shows the same lines, one text at a time.
        XCTAssertEqual(WaitingPlace.lines(for: one, timeZone: utc),
                       WaitingPlace.Lines(place: "Terminal · ✳ Pisica pe pervaz",
                                          quote: "“Pisica doarme pe pervaz. Și visează.”", until: "until 14:42"))
        XCTAssertEqual(WaitingPlace.title(count: 2), "2 texts waiting to be inserted")
    }
}
