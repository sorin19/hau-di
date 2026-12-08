import Foundation

/// The part of a window shown at full size over the menu bar icon while a text waits for the user: a strip around the
/// cursor, so the user sees what they were writing and where the text goes. All rectangles are in window points, the
/// origin at the top left (as Accessibility and the window list give them, minus the window's origin).
public enum ZoomRegion {
    /// The strip's size: a few lines of text, as wide as the panel.
    public static let size = CGSize(width: 520, height: 160)

    /// Where the strip goes:
    /// - around the cursor, with it at three quarters of the width (the text before it is what the user recognizes);
    /// - without a cursor, around a field that fits in the strip;
    /// - for a larger field (Terminal: the whole tab), its bottom left, where a prompt usually is;
    /// - without a field either, the window's bottom left.
    /// Always inside the window, and never larger than it.
    public static func region(window: CGSize, caret: CGRect?, field: CGRect?) -> CGRect {
        let bounds = CGRect(origin: .zero, size: window)
        let width = min(size.width, window.width)
        let height = min(size.height, window.height)
        var origin: CGPoint
        if let caret, caret.height > 0, bounds.contains(CGPoint(x: caret.midX, y: caret.midY)) {
            origin = CGPoint(x: caret.midX - width * 0.75, y: caret.midY - height / 2)
        } else if let field, field.width > 0, field.height > 0, bounds.intersects(field) {
            let visible = field.intersection(bounds)
            if visible.width <= width && visible.height <= height {
                origin = CGPoint(x: visible.midX - width / 2, y: visible.midY - height / 2)
            } else {
                origin = CGPoint(x: visible.minX, y: visible.maxY - height)
            }
        } else {
            origin = CGPoint(x: 0, y: window.height - height)
        }
        origin.x = min(max(origin.x, 0), window.width - width)
        origin.y = min(max(origin.y, 0), window.height - height)
        return CGRect(x: origin.x, y: origin.y, width: width, height: height)
    }

    /// `rect` as fractions of `container` (0...1 on each axis): to mark one picture's area on another.
    public static func unit(_ rect: CGRect, in container: CGRect) -> CGRect {
        guard container.width > 0, container.height > 0 else { return .zero }
        return CGRect(x: (rect.minX - container.minX) / container.width,
                      y: (rect.minY - container.minY) / container.height,
                      width: rect.width / container.width, height: rect.height / container.height)
    }
}
