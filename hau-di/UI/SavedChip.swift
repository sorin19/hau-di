import SwiftUI

/// The time saved compared with typing: green when dictating was faster, red when typing would have been. Boxed like
/// the other fields (the CPM one next to it, the search), in the size of the text around it: small in a dictation's
/// card, as tall as the CPM field in the totals.
struct SavedChip: View {
    let seconds: Double
    /// Texts whose width the chip reserves, its own value on the right, so that a list of chips lines up: the total
    /// (TimeSaved.widestTexts), History's cards (TimeSaved.widestDictationTexts), the values of the panel's dictations.
    /// Empty: as wide as its own text.
    var widthTemplates: [String] = []

    var body: some View {
        ZStack(alignment: .trailing) {
            // Once each: ForEach needs distinct ids, and two dictations can have the same value.
            ForEach(Array(Set(widthTemplates)).sorted(), id: \.self) { text in
                Text(verbatim: text).hidden().accessibilityHidden(true)
            }
            Text(TimeSaved.format(seconds))
                .foregroundStyle(seconds >= 0 ? Color.green : Color.red)
        }
        .fontDesign(.monospaced)
        .fontWeight(.semibold)
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.primary.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
        .fixedSize()
    }
}
