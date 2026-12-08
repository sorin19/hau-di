import AppKit

/// Right click on the menu bar icon: a small menu to discard the texts waiting for the user to come back to their
/// field (they stay in History). MenuBarExtra has no API for it: a local event monitor catches the right click on
/// the icon's button, and the click goes no further (it doesn't also open the panel).
@MainActor
enum MenuBarContextMenu {
    private static var monitor: Any?
    private static var waitingCount: () -> Int = { 0 }
    private static var discard: () -> Void = {}

    static func install(waitingCount: @escaping () -> Int, discard: @escaping () -> Void) {
        self.waitingCount = waitingCount
        self.discard = discard
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown) { event in
            MainActor.assumeIsolated { showIfOnIcon(event) } ? nil : event
        }
    }

    /// Shows the menu if the right click is on the icon; true when it was.
    private static func showIfOnIcon(_ event: NSEvent) -> Bool {
        guard let button = MenuBarPanel.statusBarButton(), event.window === button.window,
              button.bounds.contains(button.convert(event.locationInWindow, from: nil)) else { return false }
        WaitingPreview.shared.dismiss()
        let count = waitingCount()
        let title = switch count {
        case 0: "No texts waiting"
        case 1: "Discard the waiting text"
        default: "Discard the \(count) waiting texts"
        }
        let action = MenuAction { discard() }
        let item = NSMenuItem(title: title, action: count > 0 ? #selector(MenuAction.runHandler) : nil,
                              keyEquivalent: "")
        item.target = action
        item.isEnabled = count > 0
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(item)
        // The menu runs until it closes: the item's target must live until then.
        withExtendedLifetime(action) {
            NSMenu.popUpContextMenu(menu, with: event, for: button)
        }
        return true
    }
}

/// The target of a menu item that runs a closure.
private final class MenuAction: NSObject {
    private let handler: () -> Void

    init(_ handler: @escaping () -> Void) {
        self.handler = handler
    }

    // Not "perform": NSObject already has perform(_:), and the selector would be ambiguous.
    @objc func runHandler() {
        handler()
    }
}
