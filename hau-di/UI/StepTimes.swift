import SwiftUI

/// The steps of a dictation without their names: each is the rhombus in its state color (as in the menu bar and the
/// pill: red while you speak, green while Whisper transcribes, orange while Claude corrects) and its duration.
/// In the menu bar panel and in History's cards; the font and the color of the text come from the place.
struct StepTimes: View {
    let entry: HistoryEntry

    var body: some View {
        HStack(spacing: 10) {
            ForEach(MiniHistory.steps(of: entry), id: \.step) { step in
                HStack(spacing: 3) {
                    StatusDiamond(color: Self.tone(of: step.step).color(onDark: true))
                        .frame(width: 8, height: 8)
                    Text(step.duration)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(MiniHistory.durations(of: entry))
    }

    private static func tone(of step: MiniHistory.Step) -> BrandTone {
        switch step {
        case .audio: return StatusTint.recording.tone ?? .red
        case .transcription: return StatusTint.transcribing.tone ?? .green
        case .claude: return StatusTint.correcting.tone ?? .orange
        }
    }
}

/// The tokens of Claude's correction, with arrows instead of words: ↑ the new ones sent, ⟳ those read from the cache
/// (sent too, but cheaper), ↓ those received. The three don't overlap; the hint says it in words, with the total.
struct TokenCounts: View {
    let usage: CorrectionUsage

    var body: some View {
        HStack(spacing: 8) {
            count(usage.newInputTokens, symbol: "arrow.up")
            count(usage.cacheReadTokens, symbol: "arrow.triangle.2.circlepath")
            count(usage.outputTokens, symbol: "arrow.down")
        }
        .help(usage.tokensHelp)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(usage.tokensHelp)
    }

    private func count(_ value: Int, symbol: String) -> some View {
        HStack(spacing: 2) {
            Image(systemName: symbol)
            // Verbatim: without the thousands separator of the system language ("1,920" or "1.920").
            Text(verbatim: String(value))
        }
    }
}
