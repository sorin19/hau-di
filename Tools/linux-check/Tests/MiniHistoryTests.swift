import XCTest
@testable import HauDiCore

final class MiniHistoryTests: XCTestCase {
    let calendar = MonthGrid.calendar(timeZone: TimeZone(identifier: "UTC")!)

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func entry(_ text: String, minutesAgo: Int = 0, correction: Double? = 2.6) -> HistoryEntry {
        HistoryEntry(date: date(2026, 12, 3, 14, 32).addingTimeInterval(Double(-minutesAgo * 60)), appName: "Terminal",
                     rawText: text, finalText: text, engine: "whisper", correctedBy: nil, audioDuration: 18.44,
                     transcriptionTime: 1.73, correctionTime: correction, note: nil, windowTitle: "zsh — 80×24")
    }

    func testTheNewestFive() {
        let history = (0..<8).map { entry("d\($0)", minutesAgo: $0) }
        XCTAssertEqual(MiniHistory.entries(history: history, last: history[0], historyEnabled: true).map(\.finalText),
                       ["d0", "d1", "d2", "d3", "d4"], "newest first, as the history keeps them")
        XCTAssertEqual(MiniHistory.entries(history: history, last: history[0], historyEnabled: false).map(\.finalText),
                       ["d0"], "history off: only the last dictation")
        XCTAssertEqual(MiniHistory.entries(history: [], last: history[2], historyEnabled: true).map(\.finalText),
                       ["d2"], "history just emptied: the last dictation is still shown")
        XCTAssertTrue(MiniHistory.entries(history: [], last: nil, historyEnabled: true).isEmpty)
    }

    func testTime() {
        let now = date(2026, 12, 3, 15, 0)
        XCTAssertEqual(MiniHistory.time(of: date(2026, 12, 3, 14, 32), now: now, calendar: calendar), "14:32")
        XCTAssertEqual(MiniHistory.time(of: date(2026, 12, 2, 18, 5), now: now, calendar: calendar), "Yesterday 18:05")
        XCTAssertEqual(MiniHistory.time(of: date(2026, 11, 28, 9, 7), now: now, calendar: calendar), "28 Nov 09:07")
        XCTAssertEqual(MiniHistory.time(of: date(2025, 12, 28, 18, 5), now: now, calendar: calendar),
                       "28 Dec 2025 18:05")
    }

    func testHeaderWithoutTheWindowTitle() {
        let now = date(2026, 12, 3, 15, 0)
        var dictation = entry("x")
        XCTAssertEqual(MiniHistory.header(of: dictation, now: now, calendar: calendar), "14:32 · Terminal",
                       "no window title, no cost without Claude")
        dictation.usage = CorrectionUsage(model: "claude-opus-5-5", inputTokens: 120, outputTokens: 400,
                                          cacheReadTokens: 2_000, cacheWriteTokens: 0, fastMode: true)
        let cost = try? XCTUnwrap(dictation.costUSD)
        XCTAssertEqual(MiniHistory.header(of: dictation, now: now, calendar: calendar),
                       "14:32 · Terminal · " + CostFormat.usd(cost ?? -1))
        dictation.appName = nil
        dictation.usage = nil
        XCTAssertEqual(MiniHistory.header(of: dictation, now: now, calendar: calendar), "14:32")
    }

    func testStepsInOrder() {
        let steps = MiniHistory.steps(of: entry("x"))
        XCTAssertEqual(steps.map(\.step), [.audio, .transcription, .claude], "red, green, orange in the panel")
        XCTAssertEqual(steps.map(\.duration), ["18.4 s", "1.73 s", "2.6 s"], "the panel shows only these")
        XCTAssertEqual(steps.map(\.text), ["audio 18.4 s", "transcription 1.73 s", "Claude 2.6 s"])
        XCTAssertEqual(MiniHistory.steps(of: entry("x", correction: nil)).map(\.step), [.audio, .transcription])
    }

    func testDurationsWithoutTokens() {
        XCTAssertEqual(MiniHistory.durations(of: entry("x")), "audio 18.4 s · transcription 1.73 s · Claude 2.6 s")
        XCTAssertEqual(MiniHistory.durations(of: entry("x", correction: nil)), "audio 18.4 s · transcription 1.73 s")
    }

    func testSavedExplanation() {
        let text = String(repeating: "a", count: 100)
        XCTAssertEqual(TimeSaved.explanation(for: entry(text), charactersPerMinute: 200),
                       "Typing these 100 characters at 200 per minute: 30.0 s. Dictating them: 22.8 s "
                       + "(speaking, transcription and Claude).")
    }
}
