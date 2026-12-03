import Foundation

/// The rules of a whole-number field (the typing speed): only digits, ↑ / ↓ step the value, and it stays in a range.
public enum NumberInput {
    /// The digits of what was typed, at most as many as the largest value has: "2a5x" → "25".
    public static func digits(_ text: String, range: ClosedRange<Int>) -> String {
        String(text.filter { $0.isASCII && $0.isNumber }.prefix(String(range.upperBound).count))
    }

    /// A value typed so far, once it is valid, so the totals follow the typing: "2" is not yet (under 20), "22" is.
    public static func live(_ text: String, range: ClosedRange<Int>) -> Int? {
        Int(text).flatMap { range.contains($0) ? $0 : nil }
    }

    /// The value after ↑ (+1) or ↓ (−1), ±10 with Shift, from what the field shows (`current` if it is empty).
    public static func stepped(_ text: String, by step: Int, current: Int, range: ClosedRange<Int>) -> Int {
        clamped((Int(text) ?? current) + step, range)
    }

    /// What the field keeps when editing ends: the typed value within the range; an empty field keeps `current`.
    public static func committed(_ text: String, current: Int, range: ClosedRange<Int>) -> Int {
        clamped(Int(text) ?? current, range)
    }

    public static func clamped(_ value: Int, _ range: ClosedRange<Int>) -> Int {
        min(range.upperBound, max(range.lowerBound, value))
    }
}
