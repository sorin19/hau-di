import Foundation

/// The text on each side of the cursor, from a field's whole text.
public enum CursorText {
    /// `location` and `length` (UTF-16, as Accessibility gives them) are the cursor or the selection, which the
    /// dictation replaces: "after" starts where it ends. At most `before` and `after` UTF-16 units on each side, a few
    /// more where that would split a character.
    public static func split(_ text: String, location: Int, length: Int = 0,
                             before: Int, after: Int) -> (before: String, after: String) {
        let whole = text as NSString
        let start = min(max(0, location), whole.length)
        let end = min(start + max(0, length), whole.length)
        func slice(_ from: Int, _ to: Int) -> String {
            guard from < to else { return "" }
            return whole.substring(with: whole.rangeOfComposedCharacterSequences(for: NSRange(location: from, length: to - from)))
        }
        return (slice(max(0, start - before), start), slice(end, min(whole.length, end + after)))
    }
}

/// How much of the text on one side of the cursor goes to Claude with a dictation, in words.
public struct ContextLength: Sendable {
    /// The choices in Settings: from nothing up to this many words on each side, in steps.
    public static let before = 0...400
    public static let after = 0...200
    public static let step = 25

    public let words: Int

    public init(words: Int) {
        self.words = words
    }

    /// Text with few spaces (links, code) is cut here, so it can't cost much more than the same number of plain words.
    public var maxCharacters: Int { words * 10 }

    /// What to read from the field: a little more than what is sent, so that the cut can fall between words.
    public var charactersToRead: Int { words == 0 ? 0 : maxCharacters + 100 }

    /// The last words of the text before the cursor, with the spaces and line breaks between and after them.
    public func last(of text: String) -> String {
        let kept = text.suffix(maxCharacters)
        var found = kept.split(whereSeparator: \.isWhitespace)
        // The limit fell inside a word: that word goes, unless it is all there is.
        if found.count > 1, kept.startIndex > text.startIndex, found[0].startIndex == kept.startIndex,
           !text[text.index(before: kept.startIndex)].isWhitespace {
            found.removeFirst()
        }
        guard let first = found.suffix(words).first else { return "" }
        return String(text[first.startIndex...])
    }

    /// The first words of the text after the cursor, with the spaces and line breaks before and between them.
    public func first(of text: String) -> String {
        let kept = text.prefix(maxCharacters)
        var found = kept.split(whereSeparator: \.isWhitespace)
        if found.count > 1, kept.endIndex < text.endIndex, found[found.count - 1].endIndex == kept.endIndex,
           !text[kept.endIndex].isWhitespace {
            found.removeLast()
        }
        guard let last = found.prefix(words).last else { return "" }
        return String(text[..<last.endIndex])
    }
}
