import Foundation

/// The recent dictations at the bottom of the menu bar panel: which ones, their time and their durations.
public enum MiniHistory {
    /// How many dictations the panel shows.
    public static let count = 5

    /// The newest dictations: from the history when it is kept; otherwise (or when it was emptied) only the last one.
    public static func entries(history: [HistoryEntry], last: HistoryEntry?, historyEnabled: Bool) -> [HistoryEntry] {
        if historyEnabled, !history.isEmpty { return Array(history.prefix(count)) }
        return last.map { [$0] } ?? []
    }

    /// "14:32" today, "Yesterday 18:05", "2 Dec 18:05" this year, "28 Dec 2025 18:05" before; in English, as the app.
    public static func time(of date: Date, now: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "HH:mm"
        let clock = formatter.string(from: date)
        if calendar.isDate(date, inSameDayAs: now) { return clock }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday " + clock
        }
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        formatter.dateFormat = sameYear ? "d MMM HH:mm" : "d MMM yyyy HH:mm"
        return formatter.string(from: date)
    }

    /// "14:32 · Terminal · $0.019": when, the app (its window title is left to History) and what Claude cost.
    public static func header(of entry: HistoryEntry, now: Date, calendar: Calendar) -> String {
        [time(of: entry.date, now: now, calendar: calendar), entry.appName, entry.costUSD.map(CostFormat.usd)]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    /// The steps of a dictation; the panel and History draw each as the rhombus in its state color and the duration,
    /// no name.
    public enum Step: Hashable, Sendable {
        case audio, transcription, claude

        public var name: String {
            switch self {
            case .audio: return "audio"
            case .transcription: return "transcription"
            case .claude: return "Claude"
            }
        }
    }

    public struct StepTime: Equatable, Sendable {
        public let step: Step
        /// "26.3 s": all the panel and History show, after the rhombus.
        public let duration: String
        /// "audio 26.3 s": for VoiceOver.
        public var text: String { step.name + " " + duration }
    }

    /// Audio, transcription and Claude with their durations; without Claude when there was no correction.
    public static func steps(of entry: HistoryEntry) -> [StepTime] {
        var steps = [StepTime(step: .audio, duration: String(format: "%.1f s", entry.audioDuration)),
                     StepTime(step: .transcription, duration: String(format: "%.2f s", entry.transcriptionTime))]
        if let correction = entry.correctionTime {
            steps.append(StepTime(step: .claude, duration: String(format: "%.1f s", correction)))
        }
        return steps
    }

    /// The steps in one line: "audio 26.3 s · transcription 2.15 s · Claude 3.1 s" (read aloud by VoiceOver).
    public static func durations(of entry: HistoryEntry) -> String {
        steps(of: entry).map(\.text).joined(separator: " · ")
    }
}
