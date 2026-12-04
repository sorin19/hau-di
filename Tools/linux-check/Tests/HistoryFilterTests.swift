import XCTest
@testable import HauDiCore

final class HistoryFilterTests: XCTestCase {
    let calendar = MonthGrid.calendar(timeZone: TimeZone(identifier: "UTC")!)

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func entry(_ text: String, _ date: Date, app: String? = "Safari", title: String? = nil,
                       audio: Double = 10, transcription: Double = 0.5, correction: Double? = 1.5) -> HistoryEntry {
        HistoryEntry(date: date, appName: app, rawText: text, finalText: text, engine: "whisper", correctedBy: nil,
                     audioDuration: audio, transcriptionTime: transcription, correctionTime: correction, note: nil,
                     windowTitle: title)
    }

    func testPresets() {
        let now = date(2026, 12, 3, 15)
        let lastMonth = HistoryRange.lastMonth.dates(now: now, calendar: calendar)
        XCTAssertEqual(lastMonth.from, date(2026, 11, 1, 0))
        XCTAssertEqual(lastMonth.to, date(2026, 12, 1, 0).addingTimeInterval(-1))
        XCTAssertEqual(HistoryRange.last3Months.dates(now: now, calendar: calendar).from, date(2026, 9, 3, 0))
        XCTAssertEqual(HistoryRange.thisYear.dates(now: now, calendar: calendar).from, date(2026, 1, 1, 0))
        XCTAssertEqual(HistoryRange.thisWeek.dates(now: now, calendar: calendar).from, date(2026, 11, 30, 0), "Monday")
        XCTAssertEqual(HistoryRange.thisYear.dates(now: now, calendar: calendar).to, date(2026, 12, 4, 0).addingTimeInterval(-1))
    }

    func testPickedDaysAndTitles() {
        // Picked in either order, both days included.
        let period = HistoryPeriod.days(first: date(2026, 12, 3), last: date(2026, 11, 28))
        let dates = period.dates(calendar: calendar)
        XCTAssertEqual(dates.from, date(2026, 11, 28, 0))
        XCTAssertEqual(dates.to, date(2026, 12, 4, 0).addingTimeInterval(-1))
        XCTAssertEqual(period.title(calendar: calendar), "28 Nov – 3 Dec 2026")
        XCTAssertEqual(HistoryPeriod.days(first: date(2026, 11, 1), last: date(2026, 11, 15)).title(calendar: calendar),
                       "1 – 15 Nov 2026")
        XCTAssertEqual(HistoryPeriod.days(first: date(2025, 12, 28), last: date(2026, 1, 3)).title(calendar: calendar),
                       "28 Dec 2025 – 3 Jan 2026")
        XCTAssertEqual(HistoryPeriod.days(first: date(2026, 12, 3, 8), last: date(2026, 12, 3, 20)).title(calendar: calendar),
                       "3 Dec 2026")
        XCTAssertEqual(HistoryPeriod.preset(.lastMonth).title(calendar: calendar), "Last month")
    }

    func testWidestTitlesCoverEveryTitle() {
        let widest = HistoryPeriod.widestTitles(calendar: calendar)
        XCTAssertEqual(widest.count, HistoryRange.allCases.count + 12)
        XCTAssertTrue(widest.contains("28 May 2000 – 28 May 2001"))
        XCTAssertTrue(widest.contains("This month"))
        XCTAssertEqual(Set(widest).count, widest.count, "no duplicates: they are ForEach ids")
        // Every month on both ends, two-digit days: no title has more characters than the longest of them.
        let longest = widest.map(\.count).max() ?? 0
        let titles = [HistoryPeriod.days(first: date(2025, 12, 31), last: date(2026, 12, 31)),
                      .days(first: date(2025, 9, 30), last: date(2026, 1, 31)),
                      .days(first: date(2026, 11, 28), last: date(2026, 12, 31)),
                      .days(first: date(2026, 11, 1), last: date(2026, 11, 30))].map { $0.title(calendar: calendar) }
        XCTAssertEqual(titles.first, "31 Dec 2025 – 31 Dec 2026")
        XCTAssertTrue(titles.allSatisfy { $0.count <= longest }, "\(titles) vs \(longest)")
    }

    func testFilterByPeriodAppAndSearch() {
        let now = date(2026, 12, 3, 15)
        let entries = [
            entry("Ședința de mâine e la 10", date(2026, 12, 3), title: "GitHub - hau-di"),
            entry("Salut, ce faci?", date(2026, 12, 2), app: "Messages"),
            entry("Mesaj vechi", date(2026, 10, 5)),
            entry("Fără aplicație", date(2026, 12, 1), app: nil),
        ]
        var filter = HistoryFilter.standard
        XCTAssertEqual(filter.apply(to: entries, now: now, calendar: calendar).count, 3, "this month")
        filter.app = "Safari"
        XCTAssertEqual(filter.apply(to: entries, now: now, calendar: calendar).map(\.finalText), ["Ședința de mâine e la 10"])

        filter = HistoryFilter(period: .preset(.all), query: "SEDINTA")
        XCTAssertEqual(filter.apply(to: entries, now: now, calendar: calendar).count, 1, "without diacritics, any case")
        filter.query = "github"
        XCTAssertEqual(filter.apply(to: entries, now: now, calendar: calendar).count, 1, "in the window title")
        filter.query = "  "
        XCTAssertEqual(filter.apply(to: entries, now: now, calendar: calendar).count, 4)

        filter = HistoryFilter(period: .days(first: date(2026, 10, 1), last: date(2026, 10, 31)))
        XCTAssertEqual(filter.apply(to: entries, now: now, calendar: calendar).map(\.finalText), ["Mesaj vechi"])
    }

    func testAppsMostUsedFirstWithoutWindowTitles() {
        let now = date(2026, 12, 3, 15)
        let entries = [
            entry("a", date(2026, 12, 3), title: "Tab 1"), entry("b", date(2026, 12, 3), title: "Tab 2"),
            entry("c", date(2026, 12, 2), app: "Slack"), entry("d", date(2026, 12, 2), app: "Notes"),
            entry("e", date(2026, 12, 2), app: "Notes"), entry("f", date(2026, 12, 1), app: "Notes"),
            entry("g", date(2026, 12, 1), app: nil), entry("h", date(2026, 10, 1), app: "Mail"),
        ]
        // The counts leave out the chosen app, so the other apps stay in the list.
        let apps = HistoryFilter(app: "Slack").apps(in: entries, now: now, calendar: calendar)
        XCTAssertEqual(apps.map(\.name), ["Notes", "Safari", "Slack"], "one Safari, whatever the tabs; Mail is older")
        XCTAssertEqual(apps.map(\.count), [3, 2, 1])
    }

    func testMonthGrid() {
        let december = MonthGrid.cells(of: date(2026, 12, 15), calendar: calendar)
        XCTAssertNil(december[0], "1 December 2026 is a Tuesday: one empty cell")
        XCTAssertEqual(december.count, 1 + 31)
        XCTAssertEqual(december[1], date(2026, 12, 1, 0))
        let february = MonthGrid.cells(of: date(2027, 2, 10), calendar: calendar)
        XCTAssertEqual(february.count, 28, "1 February 2027 is a Monday: no empty cell")
        XCTAssertEqual(february.first ?? nil, date(2027, 2, 1, 0))
        XCTAssertEqual(MonthGrid.month(of: date(2026, 12, 15), calendar: calendar), date(2026, 12, 1, 0))

        // Six weeks for every month: the calendar keeps its height while scrolling.
        let shortest = MonthGrid.sixWeeks(of: date(2027, 2, 10), calendar: calendar)
        XCTAssertEqual(shortest.count, 42)
        XCTAssertEqual(shortest[27], date(2027, 2, 28, 0))
        XCTAssertTrue(shortest[28...].allSatisfy { $0 == nil })
        XCTAssertEqual(MonthGrid.sixWeeks(of: date(2026, 12, 15), calendar: calendar).count, 42)
    }

    func testScrollMonthsAndYears() {
        let month = { (year: Int, month: Int) in self.date(year, month, 1, 0) }
        // The history starts on 20 November 2026: the whole of 2026, up to this month.
        let now = date(2026, 12, 3, 15)
        let months = MonthGrid.scrollMonths(firstDictation: date(2026, 11, 20), periodEnd: now, now: now,
                                            calendar: calendar)
        XCTAssertEqual(months.first, month(2026, 1))
        XCTAssertEqual(months.last, month(2026, 12))
        XCTAssertEqual(months.count, 12)
        XCTAssertEqual(MonthGrid.years(of: months, calendar: calendar), [2026])
        XCTAssertEqual(MonthGrid.scrollMonths(firstDictation: nil, periodEnd: now, now: now, calendar: calendar), months)

        // Days picked in 2025 (before the history): 2025 is included.
        let withOldPeriod = MonthGrid.scrollMonths(firstDictation: date(2026, 11, 20), periodEnd: date(2025, 3, 10),
                                                   now: now, calendar: calendar)
        XCTAssertEqual(withOldPeriod.first, month(2025, 1))
        XCTAssertEqual(withOldPeriod.count, 24)
        XCTAssertEqual(MonthGrid.years(of: withOldPeriod, calendar: calendar), [2025, 2026])

        // In January, with a history from January: December too, since two months are always shown.
        let january = date(2027, 1, 5)
        XCTAssertEqual(MonthGrid.scrollMonths(firstDictation: date(2027, 1, 2), periodEnd: january, now: january,
                                              calendar: calendar),
                       [month(2026, 12), month(2027, 1)])

        // The left month stays within the strip: the last month can only be on the right.
        XCTAssertEqual(MonthGrid.clampedLeft(month(2026, 12), in: withOldPeriod), month(2026, 11))
        XCTAssertEqual(MonthGrid.clampedLeft(month(2024, 6), in: withOldPeriod), month(2025, 1))
        XCTAssertEqual(MonthGrid.clampedLeft(month(2025, 7), in: withOldPeriod), month(2025, 7))
        XCTAssertNil(MonthGrid.clampedLeft(month(2025, 7), in: []))

        // A click on a year: the same months in that year.
        XCTAssertEqual(MonthGrid.leftMonth(showing: 2025, sameMonthAs: month(2026, 12), in: withOldPeriod,
                                           calendar: calendar), month(2025, 11))
        XCTAssertEqual(MonthGrid.leftMonth(showing: 2025, sameMonthAs: month(2026, 1), in: withOldPeriod,
                                           calendar: calendar), month(2025, 1), "December 2024 is outside: January")
        XCTAssertEqual(MonthGrid.leftMonth(showing: 2026, sameMonthAs: month(2025, 6), in: withOldPeriod,
                                           calendar: calendar), month(2026, 5))
    }

    func testTimeSaved() {
        // 100 characters at 200 per minute: 30 s of typing; 12 s from speaking to text: 18 s saved.
        let long = entry(String(repeating: "a", count: 100), date(2026, 12, 3))
        XCTAssertEqual(TimeSaved.seconds(for: long, charactersPerMinute: 200), 18, accuracy: 1e-9)
        // "Ok." dictated in 3.1 s; typing it takes 0.9 s.
        let short = entry("Ok.", date(2026, 12, 3), audio: 1.2, transcription: 0.4, correction: 1.5)
        XCTAssertEqual(TimeSaved.seconds(for: short, charactersPerMinute: 200), -2.2, accuracy: 1e-9)
        XCTAssertEqual(TimeSaved.total([long, short], charactersPerMinute: 200), 15.8, accuracy: 1e-9)
        XCTAssertEqual(TimeSaved.seconds(for: entry("🤷", date(2026, 12, 3), correction: nil), charactersPerMinute: 200),
                       0.3 - 10.5, accuracy: 1e-9, "an emoji is one character; no Claude time")
        XCTAssertEqual(TimeSaved.seconds(for: long, charactersPerMinute: 0), 6000 - 12, accuracy: 1e-9, "never divides by 0")
    }

    func testNumberInput() {
        let range = TimeSaved.typingSpeedRange
        XCTAssertEqual(NumberInput.digits("2a5x", range: range), "25")
        XCTAssertEqual(NumberInput.digits("12345", range: range), "123", "three digits at most (999)")
        XCTAssertEqual(NumberInput.digits("٢٥٠", range: range), "", "only 0–9")
        XCTAssertNil(NumberInput.live("2", range: range), "still typing: under 20")
        XCTAssertEqual(NumberInput.live("22", range: range), 22)
        XCTAssertNil(NumberInput.live("", range: range))
        XCTAssertEqual(NumberInput.stepped("225", by: 1, current: 200, range: range), 226)
        XCTAssertEqual(NumberInput.stepped("", by: -10, current: 200, range: range), 190, "empty: from the value")
        XCTAssertEqual(NumberInput.stepped("995", by: 10, current: 200, range: range), 999)
        XCTAssertEqual(NumberInput.stepped("20", by: -1, current: 200, range: range), 20)
        XCTAssertEqual(NumberInput.committed("5", current: 200, range: range), 20)
        XCTAssertEqual(NumberInput.committed("", current: 225, range: range), 225, "empty: the old value")
    }

    func testTypingSpeedLimits() {
        XCTAssertEqual(TimeSaved.clampedTypingSpeed(225), 225)
        XCTAssertEqual(TimeSaved.clampedTypingSpeed(999), 999)
        XCTAssertEqual(TimeSaved.clampedTypingSpeed(1000), 999, "three digits at most")
        XCTAssertEqual(TimeSaved.clampedTypingSpeed(5), 20)
        XCTAssertTrue(TimeSaved.typingSpeedRange.contains(TimeSaved.defaultTypingSpeed))
    }

    /// The period is saved between launches: a preset stays relative ("Last month" follows the calendar), picked
    /// days stay the same days.
    func testPeriodSurvivesSaving() throws {
        let periods: [HistoryPeriod] = [.preset(.lastMonth), .preset(.all),
                                        .days(first: date(2026, 11, 28, 0), last: date(2026, 12, 3, 0))]
        for period in periods {
            let data = try JSONEncoder().encode(period)
            XCTAssertEqual(try JSONDecoder().decode(HistoryPeriod.self, from: data), period)
        }
        let saved = try JSONEncoder().encode(HistoryPeriod.preset(.thisWeek))
        let later = date(2027, 1, 20, 9)
        XCTAssertEqual(try JSONDecoder().decode(HistoryPeriod.self, from: saved).dates(now: later, calendar: calendar).from,
                       date(2027, 1, 18, 0), "this week, as of the day it is read")
        XCTAssertNil(try? JSONDecoder().decode(HistoryPeriod.self, from: Data(#"{"preset":{"_0":"nextDecade"}}"#.utf8)),
                     "an unknown preset fails; the app falls back to the standard period")
    }

    func testFormat() {
        XCTAssertEqual(TimeSaved.format(7), "+7 s")
        XCTAssertEqual(TimeSaved.format(-5.6), "−5.6 s")
        XCTAssertEqual(TimeSaved.format(0.04), "0 s")
        XCTAssertEqual(TimeSaved.format(9.96), "+10 s")
        XCTAssertEqual(TimeSaved.format(14.4), "+14 s")
        XCTAssertEqual(TimeSaved.format(125), "+2 min 5 s")
        XCTAssertEqual(TimeSaved.format(120), "+2 min")
        XCTAssertEqual(TimeSaved.format(-61), "−1 min 1 s")
        XCTAssertEqual(TimeSaved.format(5_100), "+1 h 25 min")
        XCTAssertEqual(TimeSaved.format(7_200), "+2 h")
    }

    func testWidestDictationCoversEveryDictation() {
        let widest = TimeSaved.widestDictationTexts.map(\.count).max() ?? 0
        XCTAssertEqual(TimeSaved.format(3_599), "+59 min 59 s")
        XCTAssertEqual(TimeSaved.format(-3_599), "−59 min 59 s")
        // Up to ten hours saved by one dictation (far beyond what is possible), every second.
        for seconds in stride(from: -3_600.0, through: 36_000, by: 0.7) {
            XCTAssertLessThanOrEqual(TimeSaved.format(seconds).count, widest, TimeSaved.format(seconds))
        }
    }

    func testWidestTotalsCoverEveryText() {
        let widest = TimeSaved.widestTexts.map(\.count).max() ?? 0
        XCTAssertEqual(TimeSaved.format(99_999 * 3_600 + 59 * 60), "+99999 h 59 min")
        XCTAssertEqual(TimeSaved.format(-(99_999 * 3_600 + 59 * 60)), "−99999 h 59 min")
        let samples: [Double] = [0.04, -5.6, 59.4, 3_599, -3_599, 86_399, 9_999 * 3_600 + 3_540]
        for seconds in samples {
            XCTAssertLessThanOrEqual(TimeSaved.format(seconds).count, widest, TimeSaved.format(seconds))
        }
    }
}
