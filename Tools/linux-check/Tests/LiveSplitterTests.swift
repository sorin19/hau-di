import XCTest
@testable import HauDiCore

/// Cutting a dictation while it is still being recorded, and putting its parts back together.
final class LiveSplitterTests: XCTestCase {
    private let rate = 16_000
    /// The longest piece (28 s).
    private let maxSeconds = AudioSplitter.longestPiece

    /// "Speech" (a loud tone with a little variation) for the given seconds, with pauses (silence) at the given times.
    private func speech(seconds: Double, pauses: [(at: Double, length: Double)] = []) -> [Float] {
        var samples = (0..<Int(seconds * Double(rate))).map { index -> Float in
            let t = Float(index) / Float(rate)
            return 0.3 * sin(2 * .pi * 220 * t) * (0.8 + 0.2 * sin(2 * .pi * 3 * t))
        }
        for pause in pauses {
            let from = Int(pause.at * Double(rate))
            let to = min(samples.count, from + Int(pause.length * Double(rate)))
            for index in from..<to { samples[index] = 0 }
        }
        return samples
    }

    private func seconds(_ sample: Int?) -> Double? { sample.map { Double($0) / Double(rate) } }

    func testShortDictationIsNeverCut() {
        // Under 12 s, even with a long pause: transcribed whole once the user stops, as before.
        XCTAssertNil(LiveSplitter.cut(speech(seconds: 11.5, pauses: [(6, 1)]), maxSeconds: maxSeconds))
    }

    func testCutAtTheFirstClearPauseAfterTwelveSeconds() throws {
        // The pause at 5 s would leave too short a piece; the one at 13 s is the first after 12 s.
        let audio = speech(seconds: 20, pauses: [(5, 0.8), (13, 0.6), (16, 0.9)])
        let cut = try XCTUnwrap(seconds(LiveSplitter.cut(audio, maxSeconds: maxSeconds)))
        XCTAssertEqual(cut, 13.3, accuracy: 0.05, "in the middle of the pause")
    }

    func testShortPausesDontCount() {
        // Breaths between words (0.3 s) aren't clear pauses; the piece isn't too long yet: wait.
        let audio = speech(seconds: 20, pauses: [3, 6, 9, 12, 15, 18].map { ($0, 0.3) })
        XCTAssertNil(LiveSplitter.cut(audio, maxSeconds: maxSeconds))
    }

    func testPauseStillGoingOn() throws {
        // The user is pausing right now: cut in what was heard of the pause, without waiting for the next words.
        let audio = speech(seconds: 13.8, pauses: [(13, 0.8)])
        let cut = try XCTUnwrap(seconds(LiveSplitter.cut(audio, maxSeconds: maxSeconds)))
        XCTAssertGreaterThan(cut, 13.1)
        XCTAssertLessThan(cut, 13.7)
    }

    func testTooLongWithoutAClearPause() throws {
        // 26.5 s with only short pauses: before the piece gets too long for Whisper, the longest pause after 12 s.
        let audio = speech(seconds: 26.5, pauses: [(8, 0.4), (14, 0.3), (20, 0.45)])
        let cut = try XCTUnwrap(seconds(LiveSplitter.cut(audio, maxSeconds: maxSeconds)))
        XCTAssertGreaterThan(cut, 20)
        XCTAssertLessThan(cut, 20.45)
        // Continuous speech, no pause at all: its quietest moment, still after 12 s.
        let continuous = try XCTUnwrap(seconds(LiveSplitter.cut(speech(seconds: 26.5), maxSeconds: maxSeconds)))
        XCTAssertGreaterThanOrEqual(continuous, 12)
        XCTAssertLessThanOrEqual(continuous, 26.4)
    }

    func testLongSilenceIsCutToo() throws {
        // Hands-free, the user says nothing for half a minute: it is cut like the rest (and not sent: no speech).
        let silence = [Float](repeating: 0, count: 30 * rate)
        let cut = try XCTUnwrap(seconds(LiveSplitter.cut(silence, maxSeconds: maxSeconds)))
        XCTAssertGreaterThanOrEqual(cut, 12)
        XCTAssertFalse(AudioAnalysis.containsSpeech(silence))
    }

    func testRecordingFollowedSecondBySecond() {
        // About 77 s of dictation: sentences of 4.5-10 s, a breath (0.25 s) in the middle of each, a clear pause
        // (0.7 s) after each. Checked every second, the way LiveTranscription does it.
        let sentences = [6.5, 8, 5.5, 9, 7, 4.5, 10, 6, 8.5, 5]
        var pauses: [(at: Double, length: Double)] = []
        var clear: [(at: Double, length: Double)] = []
        var time = 0.0
        for length in sentences {
            pauses.append((time + length / 2, 0.25))
            time += length
            pauses.append((time, 0.7))
            clear.append((time, 0.7))
            time += 0.7
        }
        let audio = speech(seconds: time, pauses: pauses)

        var cuts: [Int] = []
        var start = 0
        var now = rate
        while now <= audio.count {
            if let cut = LiveSplitter.cut(Array(audio[start..<now]), maxSeconds: maxSeconds) {
                start += cut
                cuts.append(start)
            }
            now += rate
        }

        XCTAssertGreaterThanOrEqual(cuts.count, 4)
        var previous = 0
        for cut in cuts {
            let at = Double(cut) / Double(rate)
            XCTAssertTrue(clear.contains { at > $0.at && at < $0.at + $0.length }, "cut at \(at) s, not between sentences")
            let piece = Double(cut - previous) / Double(rate)
            XCTAssertGreaterThanOrEqual(piece, LiveSplitter.shortest)
            XCTAssertLessThanOrEqual(piece, maxSeconds)
            previous = cut
        }
        // What is left when the user stops: less than a piece.
        XCTAssertLessThan(Double(audio.count - previous) / Double(rate), maxSeconds)
    }

    func testPartsJoinedInOrder() {
        let first = SpeechTranscript(text: " Am terminat primul capitol.",
                                     words: [TranscribedWord(text: " Am", probability: 0.99),
                                             TranscribedWord(text: " terminat", probability: 0.97),
                                             TranscribedWord(text: " primul", probability: 0.95),
                                             TranscribedWord(text: " capitol.", probability: 0.9)])
        let silence = SpeechTranscript(text: "  ")
        let second = SpeechTranscript(text: "Urmeaza al doilea.",
                                      words: [TranscribedWord(text: "Urmeaza", probability: 0.4),
                                              TranscribedWord(text: " al", probability: 0.98),
                                              TranscribedWord(text: " doilea.", probability: 0.96)])
        let joined = SpeechTranscript.joined([first, silence, second])
        XCTAssertEqual(joined.text, "Am terminat primul capitol. Urmeaza al doilea.")
        XCTAssertEqual(joined.words.map(\.text),
                       [" Am", " terminat", " primul", " capitol.", " Urmeaza", " al", " doilea."])
        XCTAssertEqual(joined.words[4].probability, 0.4, "each word keeps its own score")
        // A single part comes out as it was; no parts give an empty transcript.
        XCTAssertEqual(SpeechTranscript.joined([second]).text, "Urmeaza al doilea.")
        XCTAssertEqual(SpeechTranscript.joined([]).text, "")
    }
}
