import SwiftUI

/// A menu that keeps its width when its options change. macOS makes a menu as wide as its widest option, so a menu
/// whose list changes (the apps of a period, the effort levels of a model) grows and shrinks. A hidden twin listing
/// every possible option sets the width, and the real menu is stretched to it.
struct SteadyWidth<Content: View, Twin: View>: View {
    private let alignment: Alignment
    private let content: Content
    private let twin: Twin

    init(alignment: Alignment = .leading, @ViewBuilder content: () -> Content, @ViewBuilder twin: () -> Twin) {
        self.alignment = alignment
        self.content = content()
        self.twin = twin()
    }

    var body: some View {
        ZStack(alignment: alignment) {
            twin.hidden().accessibilityHidden(true)
            content.frame(maxWidth: .infinity, alignment: alignment)
        }
        .fixedSize()
    }
}
