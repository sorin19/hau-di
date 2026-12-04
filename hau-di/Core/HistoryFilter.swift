import Foundation

/// The period shown in History: a preset (recomputed each time, so "Today" follows the clock) or the days picked in
/// the calendar, the first and the last included. Codable: the app remembers it between launches.
public enum HistoryPeriod: Hashable, Codable, Sendable {
    case preset(HistoryRange)
    case days(first: Date, last: Date)

    /// [start, end] inclusive.
    public func dates(now: Date = Date(), calendar: Calendar = .current) -> (from: Date, to: Date) {
        switch self {
        case .preset(let range):
            return range.dates(now: now, calendar: calendar)
        case .days(let first, let last):
            let start = calendar.startOfDay(for: min(first, last))
            let lastDay = calendar.startOfDay(for: max(first, last))
            return (start, calendar.date(byAdding: DateComponents(day: 1, second: -1), to: lastDay) ?? lastDay)
        }
    }

    /// The text of the period field: "This month", "3 Dec 2026", "1 – 15 Nov 2026", "28 Nov – 3 Dec 2026",
    /// "28 Dec 2025 – 3 Jan 2026".
    public func title(calendar: Calendar = .current) -> String {
        switch self {
        case .preset(let range):
            return range.title
        case .days(let first, let last):
            let (start, end) = (min(first, last), max(first, last))
            func format(_ date: Date, _ pattern: String) -> String {
                let formatter = DateFormatter()
                formatter.locale = Locale(identifier: "en_US_POSIX")
                formatter.calendar = calendar
                formatter.timeZone = calendar.timeZone
                formatter.dateFormat = pattern
                return formatter.string(from: date)
            }
            if calendar.isDate(start, inSameDayAs: end) { return format(end, "d MMM yyyy") }
            let sameYear = calendar.component(.year, from: start) == calendar.component(.year, from: end)
            let sameMonth = sameYear && calendar.component(.month, from: start) == calendar.component(.month, from: end)
            let from = format(start, sameMonth ? "d" : sameYear ? "d MMM" : "d MMM yyyy")
            return "\(from) – \(format(end, "d MMM yyyy"))"
        }
    }

    /// The widest titles the period field can show: every preset, and for each month a range across two years with
    /// two-digit days ("28 May 2000 – 28 May 2001"), so the widest month is among them. Sized to these, with
    /// fixed-width digits, the field keeps one width whatever the period.
    public static func widestTitles(calendar: Calendar = .current) -> [String] {
        let ranges = (1...12).compactMap { month -> String? in
            guard let first = calendar.date(from: DateComponents(year: 2000, month: month, day: 28, hour: 12)),
                  let last = calendar.date(from: DateComponents(year: 2001, month: month, day: 28, hour: 12)) else {
                return nil
            }
            return HistoryPeriod.days(first: first, last: last).title(calendar: calendar)
        }
        return HistoryRange.allCases.map(\.title) + ranges
    }
}

/// What History shows: a period, an app (or all of them) and a search text.
public struct HistoryFilter: Equatable, Sendable {
    public var period: HistoryPeriod
    /// The app name as saved with each dictation ("Safari"), without the window title; nil = all apps.
    public var app: String?
    public var query: String

    public init(period: HistoryPeriod = .preset(.thisMonth), app: String? = nil, query: String = "") {
        self.period = period
        self.app = app
        self.query = query
    }

    /// What History shows when it opens.
    public static let standard = HistoryFilter()

    /// The entries in the period, of the chosen app, that contain the search text.
    public func apply(to entries: [HistoryEntry], now: Date = Date(), calendar: Calendar = .current) -> [HistoryEntry] {
        inPeriodMatchingQuery(entries, now: now, calendar: calendar).filter { app == nil || $0.appName == app }
    }

    /// The apps of the entries in the period that match the search (whatever app is chosen), most used first, each
    /// with its number of dictations. Only app names: the window titles (one per Safari tab) are left to the search.
    public func apps(in entries: [HistoryEntry], now: Date = Date(), calendar: Calendar = .current) -> [AppCount] {
        var counts: [String: Int] = [:]
        for entry in inPeriodMatchingQuery(entries, now: now, calendar: calendar) {
            guard let name = entry.appName, !name.isEmpty else { continue }
            counts[name, default: 0] += 1
        }
        return counts.map { AppCount(name: $0.key, count: $0.value) }.sorted {
            $0.count != $1.count ? $0.count > $1.count
                : $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    /// The search ignores case and diacritics ("sedinta" finds "ședință") and looks in the final text, the raw
    /// transcript and the window title.
    public static func matches(_ entry: HistoryEntry, query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return [entry.finalText, entry.rawText, entry.windowTitle ?? ""].contains {
            $0.range(of: query, options: options) != nil
        }
    }

    private func inPeriodMatchingQuery(_ entries: [HistoryEntry], now: Date, calendar: Calendar) -> [HistoryEntry] {
        let dates = period.dates(now: now, calendar: calendar)
        return entries.between(dates.from, dates.to).filter { Self.matches($0, query: query) }
    }
}

/// An app in History's app filter, with its number of dictations.
public struct AppCount: Identifiable, Equatable, Sendable {
    public let name: String
    public let count: Int
    public var id: String { name }
}

/// The days of a month laid out in weeks, for the calendar in History.
public enum MonthGrid {
    /// History's calendar: Gregorian, weeks starting on Monday (as in Romania), in the given time zone.
    public static func calendar(timeZone: TimeZone = .current) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        calendar.timeZone = timeZone
        return calendar
    }

    /// The first moment of the month that contains the date.
    public static func month(of date: Date, calendar: Calendar) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    /// The cells of a month: nil for the empty cells before the 1st (the week starts on Monday), then each day.
    public static func cells(of month: Date, calendar: Calendar) -> [Date?] {
        let first = self.month(of: month, calendar: calendar)
        guard let days = calendar.range(of: .day, in: .month, for: first) else { return [] }
        // weekday: 1 = Sunday ... 7 = Saturday. Empty cells before it: Monday 0, Tuesday 1 ... Sunday 6.
        let blanks = (calendar.component(.weekday, from: first) + 5) % 7
        return Array(repeating: nil, count: blanks)
            + days.map { calendar.date(byAdding: .day, value: $0 - 1, to: first) }
    }

    /// Six weeks of cells, so every month is as tall as the longest one: `cells`, then empty cells.
    public static func sixWeeks(of month: Date, calendar: Calendar) -> [Date?] {
        let cells = self.cells(of: month, calendar: calendar)
        return cells + Array(repeating: nil, count: max(0, 42 - cells.count))
    }

    /// The months the calendar scrolls through: from January of the first year (the history's, or the period's when it
    /// ends earlier) to this month; at least two, since two are shown side by side.
    public static func scrollMonths(firstDictation: Date?, periodEnd: Date, now: Date, calendar: Calendar) -> [Date] {
        let current = month(of: now, calendar: calendar)
        let firstYear = min(calendar.component(.year, from: firstDictation ?? now),
                            calendar.component(.year, from: min(periodEnd, now)))
        guard let january = calendar.date(from: DateComponents(year: firstYear, month: 1, day: 1)),
              let previous = calendar.date(byAdding: .month, value: -1, to: current) else { return [current] }
        var months: [Date] = []
        var cursor = min(january, previous)
        while cursor <= current {
            months.append(cursor)
            guard let next = calendar.date(byAdding: .month, value: 1, to: cursor) else { break }
            cursor = next
        }
        return months
    }

    /// A left month kept within `months`: two months are always shown, so the last one can only be on the right.
    public static func clampedLeft(_ left: Date, in months: [Date]) -> Date? {
        guard let first = months.first else { return nil }
        let last = months.count >= 2 ? months[months.count - 2] : first
        return min(max(left, first), last)
    }

    /// The left month that puts on the right the same month as `right`, in `year` (within `months`).
    public static func leftMonth(showing year: Int, sameMonthAs right: Date, in months: [Date],
                                 calendar: Calendar) -> Date? {
        let shift = (year - calendar.component(.year, from: right)) * 12
        guard let left = calendar.date(byAdding: .month, value: shift - 1, to: right) else { return nil }
        return clampedLeft(left, in: months)
    }

    /// The years of the months, in order, each once.
    public static func years(of months: [Date], calendar: Calendar) -> [Int] {
        var years: [Int] = []
        for month in months {
            let year = calendar.component(.year, from: month)
            if years.last != year { years.append(year) }
        }
        return years
    }
}

/// The time a dictation saved compared with typing its text.
public enum TimeSaved {
    /// Characters per minute when typing, until the user measures their own speed.
    public static let defaultTypingSpeed = 200
    /// The speeds the field accepts: three digits at most.
    public static let typingSpeedRange = 20...999

    public static func clampedTypingSpeed(_ value: Int) -> Int {
        min(typingSpeedRange.upperBound, max(typingSpeedRange.lowerBound, value))
    }

    /// Seconds saved: the time to type the final text at that speed, minus the time from speaking to having the text
    /// (the audio, the transcription and Claude). Negative when typing it would have been faster.
    public static func seconds(for entry: HistoryEntry, charactersPerMinute: Int) -> Double {
        typingSeconds(entry, charactersPerMinute: charactersPerMinute) - dictatingSeconds(entry)
    }

    public static func typingSeconds(_ entry: HistoryEntry, charactersPerMinute: Int) -> Double {
        Double(entry.finalText.count) * 60 / Double(max(1, charactersPerMinute))
    }

    public static func dictatingSeconds(_ entry: HistoryEntry) -> Double {
        entry.audioDuration + entry.transcriptionTime + (entry.correctionTime ?? 0)
    }

    public static func total(_ entries: [HistoryEntry], charactersPerMinute: Int) -> Double {
        entries.reduce(0) { $0 + seconds(for: $1, charactersPerMinute: charactersPerMinute) }
    }

    /// How the time saved of a dictation is computed, for the hint over its chip.
    public static func explanation(for entry: HistoryEntry, charactersPerMinute: Int) -> String {
        String(format: "Typing these %ld characters at %ld per minute: %.1f s. Dictating them: %.1f s "
               + "(speaking, transcription and Claude).", entry.finalText.count, charactersPerMinute,
               typingSeconds(entry, charactersPerMinute: charactersPerMinute), dictatingSeconds(entry))
    }

    /// "+7 s", "−5.6 s", "+14 s", "+2 min 5 s", "+1 h 25 min": tenths below 10 s, whole units above.
    public static func format(_ seconds: Double) -> String {
        let sign = seconds < 0 ? "−" : "+"
        let tenths = Int((abs(seconds) * 10).rounded())
        if tenths == 0 { return "0 s" }
        if tenths < 100 {
            return sign + (tenths % 10 == 0 ? "\(tenths / 10) s" : "\(tenths / 10).\(tenths % 10) s")
        }
        let total = Int(abs(seconds).rounded())
        if total < 60 { return sign + "\(total) s" }
        if total < 3600 {
            let (minutes, rest) = (total / 60, total % 60)
            return sign + (rest == 0 ? "\(minutes) min" : "\(minutes) min \(rest) s")
        }
        let (hours, minutes) = (total / 3600, total % 3600 / 60)
        return sign + (minutes == 0 ? "\(hours) h" : "\(hours) h \(minutes) min")
    }

    /// The widest totals the chip makes room for: up to five digits of hours, either sign. In a monospaced font, any
    /// shorter text fits in their width.
    public static let widestTexts = ["+99999 h 59 min", "−99999 h 59 min"]

    /// The widest a single dictation's chip can get: under an hour "+59 min 59 s", and no longer above (a dictation
    /// that saves hours is not possible). The chips in History's cards all take this width.
    public static let widestDictationTexts = ["+59 min 59 s", "−59 min 59 s"]
}
