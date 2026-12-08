import Foundation

/// Where to cut a dictation that is still being recorded, so that its pieces go to Whisper while the user is still
/// speaking (LiveTranscription): once they stop, only the audio after the last cut is left to transcribe.
///
/// Unlike AudioSplitter, the end isn't known yet. A piece is cut at the first clear pause (usually the end of a
/// sentence) once it is long enough; if none comes, at its longest pause, shortly before it would be too long for
/// Whisper's context. Each piece is transcribed on its own, so cutting only in pauses keeps sentences whole.
public enum LiveSplitter {
    /// No piece shorter than this (seconds): Whisper gets a sentence or two of context, and a dictation shorter than
    /// this is never cut (it is transcribed whole once the user stops).
    public static let shortest = 12.0
    /// A quiet stretch at least this long (seconds) is a clear pause.
    public static let clearPause = 0.5
    /// Without a clear pause, the piece is cut this many seconds before it would be too long.
    public static let margin = 2.0
    /// The last moments recorded aren't cut into: their last frame may still be half heard (seconds).
    static let endGuard = 0.1

    /// The cut, in samples from the start of `pending` (the audio recorded since the previous cut), or nil to wait for
    /// more. maxSeconds is the longest piece Whisper can take (AudioSplitter.longestPiece).
    public static func cut(_ pending: [Float], maxSeconds: Double, sampleRate: Int = 16_000) -> Int? {
        let rate = Double(sampleRate)
        let earliest = Int(min(shortest, maxSeconds / 2) * rate)
        let latest = Int((maxSeconds - margin) * rate)
        let upper = pending.count - Int(endGuard * rate)
        guard upper > earliest else { return nil }

        // The first clear pause whose middle leaves the piece long enough. What counts as quiet comes from all the
        // audio since the previous cut, so it follows the voice and the room.
        let frames = AudioSplitter.frameLevels(in: pending, from: 0, to: upper, sampleRate: sampleRate)
        let threshold = AudioSplitter.quietThreshold(frames.levels)
        let clearFrames = Int((clearPause / AudioSplitter.searchStep).rounded())
        var runStart: Int?
        // One step past the last frame closes a pause that is still going on.
        for index in 0...frames.levels.count {
            if index < frames.levels.count, frames.levels[index] <= threshold {
                if runStart == nil { runStart = index }
                continue
            }
            if let start = runStart, index - start >= clearFrames {
                let middle = frames.centers[start + (index - start - 1) / 2]
                if middle >= earliest { return middle }
            }
            runStart = nil
        }

        // No clear pause yet: wait, unless the piece is getting too long; then cut at its longest pause after the
        // shortest length (without any, its quietest moment).
        guard pending.count >= latest else { return nil }
        return AudioSplitter.cutPoint(in: pending, from: earliest, to: upper, sampleRate: sampleRate)
    }
}
