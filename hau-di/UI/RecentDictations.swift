import SwiftUI

/// The latest dictations, at the bottom of the menu bar panel. At rest: the last one, its text on three lines at
/// most. After 0.3 s of hovering (so that passing over it changes nothing) the area grows and shows the last five
/// with their details, scrolled with the trackpad or the mouse wheel; leaving it brings back the last one.
/// At the bottom of the panel, it grows only downward and never moves the buttons from under the cursor.
struct RecentDictations: View {
    let entries: [HistoryEntry]
    let typingSpeed: Int
    let now: Date
    @State private var expanded = false
    @State private var hoverTask: Task<Void, Never>?

    /// The time saved of every dictation shown: the chips take the width of the widest.
    private var chipTexts: [String] {
        entries.map { TimeSaved.format(TimeSaved.seconds(for: $0, charactersPerMinute: typingSpeed)) }
    }

    /// The area when it grows: at most this tall, then it scrolls.
    private static let expandedHeight: CGFloat = 300
    private static let hoverDelay: UInt64 = 300_000_000
    private let calendar = Calendar.current

    // Explicit: with private @State properties, the synthesized initializer is not visible from other files.
    init(entries: [HistoryEntry], typingSpeed: Int, now: Date) {
        self.entries = entries
        self.typingSpeed = typingSpeed
        self.now = now
    }

    var body: some View {
        Group {
            if expanded {
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                            if index > 0 {
                                Divider().padding(.vertical, 8)
                            }
                            card(entry, detailed: true)
                        }
                    }
                    .padding(8)
                }
                // As tall as the dictations, at most expandedHeight.
                .frame(maxHeight: Self.expandedHeight)
                .fixedSize(horizontal: false, vertical: true)
            } else if let last = entries.first {
                card(last, detailed: false)
                    .padding(8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
        // Not onHover: in the panel, opened over another app, it doesn't fire (MouseHover.swift).
        .onMouseHover { inside in
            hoverTask?.cancel()
            if inside {
                hoverTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: Self.hoverDelay)
                    if !Task.isCancelled { expanded = true }
                }
            } else {
                expanded = false
            }
        }
        .onDisappear {
            hoverTask?.cancel()
            expanded = false
        }
    }

    /// A dictation: time, app, cost, time saved and copy; then its text. With the details: the whole text (up to ten
    /// lines), what Whisper heard when it differs (no title; "=" after the text when Claude changed nothing) and how
    /// long each step took.
    private func card(_ entry: HistoryEntry, detailed: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(MiniHistory.header(of: entry, now: now, calendar: calendar))
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                // As wide as the widest of the dictations shown: the chips line up without taking the room of the
                // line on their left; the width changes only when a new dictation comes in.
                SavedChip(seconds: TimeSaved.seconds(for: entry, charactersPerMinute: typingSpeed),
                          widthTemplates: chipTexts)
                    .font(.caption2)
                CopyIconButton(text: entry.finalText)
            }
            // With the details, "=" on the text's last line when Claude gave back exactly the transcript (as in
            // History).
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                Text(entry.finalText)
                    .lineLimit(detailed ? 10 : 3)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if detailed && entry.unchangedByClaude {
                    UnchangedMark()
                }
            }
            .font(.callout)
            if detailed {
                // What Whisper heard, without a title, smaller and gray under the text; only when it differs from it.
                if entry.textChanged {
                    Text(entry.rawText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(4)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let note = entry.note {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // Only the rhombus in the step's color and the duration: no names, to save room.
                StepTimes(entry: entry)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }
}
