import Foundation

/// Transcribes a dictation in pieces while it is still being recorded. Every second it looks at the audio recorded
/// since the last cut; at a clear pause (LiveSplitter) the piece before it goes to Whisper in the background, while
/// the microphone keeps recording. When the user stops, only the audio after the last cut is left, and the parts are
/// put together in order (SpeechTranscript.joined).
///
/// A dictation shorter than LiveSplitter.shortest is never cut: it is transcribed whole. Nothing is cut while the
/// model is still loading either: then everything is transcribed at the end.
@MainActor
final class LiveTranscription {
    private let transcription: TranscriptionService
    private let language: DictationLanguage
    /// The audio recorded so far, from a given sample on.
    private let recorded: @Sendable (Int) async -> [Float]
    /// Where the next piece starts, in samples from the start of the recording.
    private var nextStart = 0
    private var pieces: [Piece] = []
    private var watcher: Task<Void, Never>?
    private var stopped = false

    private struct Piece {
        let audio: [Float]
        /// Nil for a piece without speech.
        let task: Task<SpeechTranscript?, Error>
    }

    /// How often the audio is checked for a pause.
    private static let checkInterval: UInt64 = 1_000_000_000

    init(transcription: TranscriptionService, language: DictationLanguage,
         recorded: @escaping @Sendable (Int) async -> [Float]) {
        self.transcription = transcription
        self.language = language
        self.recorded = recorded
        watcher = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: LiveTranscription.checkInterval)
                guard let self, !Task.isCancelled, !self.stopped else { return }
                await self.cutAtPause()
            }
        }
    }

    private func cutAtPause() async {
        // A model still loading: everything is transcribed at the end.
        guard transcription.isReady else { return }
        let start = nextStart
        let pending = await recorded(start)
        let maxSeconds = AudioSplitter.longestPiece
        let cut = await Task.detached(priority: .utility) {
            LiveSplitter.cut(pending, maxSeconds: maxSeconds)
        }.value
        // The recording may have stopped meanwhile: its rest is the tail, transcribed by finish().
        guard let cut, !stopped, start == nextStart else { return }
        nextStart = start + cut
        let audio = Array(pending[..<cut])
        pieces.append(Piece(audio: audio, task: transcribe(audio)))
        Log.asr.info("Live piece \(self.pieces.count): \(Double(cut) / AudioRecorder.sampleRate, format: .fixed(precision: 1)) s, sent while recording.")
    }

    private func transcribe(_ audio: [Float]) -> Task<SpeechTranscript?, Error> {
        let transcription = self.transcription
        let language = self.language
        return Task {
            // A piece without speech (a long silence) isn't sent: Whisper tends to make up text for silence.
            guard AudioAnalysis.containsSpeech(audio) else { return nil }
            return try await transcription.transcribe(audio, language: language)
        }
    }

    /// The recording stopped: no more cuts (the recorder may already be starting the next recording).
    func stop() {
        stopped = true
        watcher?.cancel()
        watcher = nil
    }

    /// Drops the pieces: the dictation was canceled or had nothing to transcribe.
    func cancel() {
        stop()
        for piece in pieces { piece.task.cancel() }
        pieces = []
    }

    /// The whole dictation's transcript, given all of its audio: the pieces already transcribed (or still being
    /// transcribed) and the rest, which starts at once, alongside a piece that isn't done yet.
    func finish(_ samples: [Float]) async throws -> SpeechTranscript {
        stop()
        let tail = Array(samples[min(nextStart, samples.count)...])
        let tailTask = transcribe(tail)
        var parts: [SpeechTranscript] = []
        for piece in pieces {
            if let part = try await result(of: piece) { parts.append(part) }
        }
        if let part = try await tailTask.value { parts.append(part) }
        return SpeechTranscript.joined(parts)
    }

    /// A piece's transcript; if it failed (e.g. the model was being reloaded), once more, now.
    private func result(of piece: Piece) async throws -> SpeechTranscript? {
        do {
            return try await piece.task.value
        } catch {
            Log.asr.error("A piece transcribed while recording failed (\(error.localizedDescription, privacy: .public)); transcribing it again.")
            return try await transcribe(piece.audio).value
        }
    }
}
