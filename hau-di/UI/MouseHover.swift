import AppKit
import SwiftUI

extension View {
    /// Like onHover, but through an AppKit tracking area that reports the mouse even when hau-di is not the active
    /// app: the menu bar panel opens over another app, and there SwiftUI's onHover can stay silent.
    func onMouseHover(_ action: @escaping (Bool) -> Void) -> some View {
        background(MouseHoverSensor(action: action))
    }
}

/// An invisible view as large as the element: it only watches the mouse entering and leaving, and lets every click
/// through to the views above it.
private struct MouseHoverSensor: NSViewRepresentable {
    let action: (Bool) -> Void

    func makeNSView(context: Context) -> SensorView {
        let view = SensorView()
        view.action = action
        return view
    }

    func updateNSView(_ view: SensorView, context: Context) {
        view.action = action
    }

    final class SensorView: NSView {
        var action: ((Bool) -> Void)?

        override init(frame: NSRect) {
            super.init(frame: frame)
            // activeAlways: also in an inactive app. inVisibleRect: follows the view's size by itself (the area
            // grows when the recent dictations open).
            addTrackingArea(NSTrackingArea(rect: .zero,
                                           options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                           owner: self, userInfo: nil))
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) is not used")
        }

        override func mouseEntered(with event: NSEvent) { action?(true) }
        override func mouseExited(with event: NSEvent) { action?(false) }

        /// A sensor only: clicks go to the views it lies under.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
