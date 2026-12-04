import SwiftUI

/// "=" in a circle on the last line of a dictation's text, when Claude gave back exactly what Whisper heard: the
/// transcript is then not shown again under the text. In History and in the menu bar panel.
/// A view next to the Text, not inside it: selected and copied, the text stays only the text.
struct UnchangedMark: View {
    var body: some View {
        Image(systemName: "equal.circle")
            .imageScale(.small)
            .foregroundStyle(.secondary)
            .help("Claude changed nothing: the final text is the transcript.")
            .accessibilityLabel("Unchanged by Claude")
    }
}
