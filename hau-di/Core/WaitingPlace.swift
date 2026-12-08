import Foundation

/// Where a text that waits for the user goes, in words: the app and the tab, from the window title at the start of the
/// dictation. For the pill and for the hint over the menu bar icon (see `AwayInsertion.waitForReturn`).
public enum WaitingPlace {
    /// The tab's name from the window title, without what every window of the app repeats: Terminal's size
    /// ("— 120×40") and the app's name after a dash ("Inbox - Google Chrome"). nil when nothing else is left.
    public static func tab(windowTitle: String?, appName: String?) -> String? {
        guard var title = windowTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else {
            return nil
        }
        if let size = title.range(of: #"\s+[—–-]\s+\d+\s*[×x]\s*\d+$"#, options: .regularExpression) {
            title.removeSubrange(size)
        }
        if let app = appName, !app.isEmpty {
            for separator in [" — ", " – ", " - "] where title.hasSuffix(separator + app) {
                title.removeLast(separator.count + app.count)
                break
            }
            if title == app { return nil }
        }
        title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? nil : title
    }

    /// A waiting text, as the hint shows it.
    public struct Item: Equatable, Sendable {
        public var app: String
        public var tab: String?
        public var text: String
        public var deadline: Date
        /// It didn't go through Claude (budget reached, an error): it goes in as Whisper heard it.
        public var uncorrected: Bool

        public init(app: String, tab: String?, text: String, deadline: Date, uncorrected: Bool = false) {
            self.app = app
            self.tab = tab
            self.text = text
            self.deadline = deadline
            self.uncorrected = uncorrected
        }
    }

    /// What the hint and the panel with pictures say about one text.
    public struct Lines: Equatable, Sendable {
        /// "Terminal · server logs"
        public let place: String
        /// The start of the text, in quotes.
        public let quote: String
        /// "until 14:42", plus ", without AI correction" if it didn't go through Claude.
        public let until: String
    }

    public static func lines(for item: Item, timeZone: TimeZone = .current) -> Lines {
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.timeZone = timeZone
        clock.dateFormat = "HH:mm"
        return Lines(place: item.tab.map { "\(item.app) · \($0)" } ?? item.app,
                     quote: "“" + preview(item.text) + "”",
                     until: "until " + clock.string(from: item.deadline)
                         + (item.uncorrected ? ", without AI correction" : ""))
    }

    /// "1 text waiting to be inserted"
    public static func title(count: Int) -> String {
        count == 1 ? "1 text waiting to be inserted" : "\(count) texts waiting to be inserted"
    }

    /// How the texts go in.
    public static func footer(count: Int) -> String {
        count == 1 ? "It goes in when you're back in that field." : "Each goes in when you're back in its field."
    }

    /// The hint over the menu bar icon while texts wait: for each, where it goes (app and tab), how it starts and
    /// until when it waits; then how it goes in. nil when nothing waits.
    public static func hint(for items: [Item], timeZone: TimeZone = .current) -> String? {
        guard !items.isEmpty else { return nil }
        var text = [title(count: items.count) + ":"]
        for item in items {
            let parts = Self.lines(for: item, timeZone: timeZone)
            text += ["", parts.place, parts.quote, parts.until]
        }
        text += ["", footer(count: items.count)]
        return text.joined(separator: "\n")
    }

    /// The start of the text on one line: at most `limit` characters, the last one "…" when it is cut.
    static func preview(_ text: String, limit: Int = 80) -> String {
        let line = text.split(whereSeparator: \.isNewline).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        guard line.count > limit else { return line }
        return String(line.prefix(limit - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }
}
