import AppKit
import SwiftUI

/// While texts wait for the user to come back to their field, hovering over the menu bar icon shows them in a small
/// panel under it, each with a picture of the window it goes to, as it was when the dictation started (General →
/// "Picture of the window in the menu bar hint"). A plain hint can't show pictures and MenuBarExtra has no hover API,
/// so this is AppKit, on the icon's button.
@MainActor
final class WaitingPreview: NSResponder {
    static let shared = WaitingPreview()

    struct Entry: Identifiable {
        let id = UUID()
        let item: WaitingPlace.Item
        let picture: WindowPicture?
        /// Shown instead of the picture when the window couldn't be captured (System Settings, for instance).
        let appIcon: NSImage?
    }

    private var entries: [Entry] = []
    private var panel: NSPanel?
    private weak var button: NSStatusBarButton?
    private var trackingArea: NSTrackingArea?
    private var showTask: Task<Void, Never>?
    private var clickMonitor: Any?

    /// As for the menu bar panel's dictations: passing over the icon shows nothing.
    private static let hoverDelay: UInt64 = 300_000_000

    /// The texts that wait; empty hides the panel.
    func update(_ entries: [Entry]) {
        self.entries = entries
        guard !entries.isEmpty else {
            hide()
            return
        }
        track()
        // SwiftUI redraws the icon (purple) after this change: check again that the area is on the current button.
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            self?.track()
        }
        if panel?.isVisible == true { show() }
    }

    /// Puts the hover area on the menu bar icon's button, once per button.
    private func track() {
        guard let current = MenuBarPanel.statusBarButton(), current !== button || trackingArea == nil else { return }
        if let trackingArea { button?.removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        current.addTrackingArea(area)
        button = current
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        guard !entries.isEmpty else { return }
        showTask?.cancel()
        showTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.hoverDelay)
            guard !Task.isCancelled else { return }
            self?.show()
        }
    }

    override func mouseExited(with event: NSEvent) {
        hide()
    }

    private func show() {
        guard !entries.isEmpty, !MenuBarPanel.isOpen, let button, let buttonWindow = button.window else { return }
        let panel = self.panel ?? makePanel()
        let content = NSHostingView(rootView: WaitingPreviewView(entries: entries))
        panel.contentView = content
        let size = content.fittingSize
        let icon = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = buttonWindow.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? icon
        let x = min(max(icon.midX - size.width / 2, screen.minX + 6), screen.maxX - size.width - 6)
        let y = max(icon.minY - 6 - size.height, screen.minY + 6)
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
        // A click on the icon opens the menu bar panel: this one goes away.
        if clickMonitor == nil {
            clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
                MainActor.assumeIsolated { WaitingPreview.shared.hide() }
                return event
            }
        }
    }

    /// Hides the panel (also on a right click on the icon, which opens its menu).
    func dismiss() {
        hide()
    }

    private func hide() {
        showTask?.cancel()
        showTask = nil
        panel?.orderOut(nil)
        if let clickMonitor {
            NSEvent.removeMonitor(clickMonitor)
            self.clickMonitor = nil
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
                            defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        self.panel = panel
        return panel
    }
}

/// The panel's content: for each waiting text, the strip around the cursor at full size (what was being written),
/// then the whole window small with the strip marked, next to where it goes, how it starts and until when.
private struct WaitingPreviewView: View {
    let entries: [WaitingPreview.Entry]

    /// The panel's inner width: the strip at full size.
    private static let width = ZoomRegion.size.width
    private static let thumbnailBox = CGSize(width: 150, height: 96)
    private static let accent = BrandTone.purple.color(onDark: true)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(WaitingPlace.title(count: entries.count))
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach(entries) { entry in
                VStack(alignment: .leading, spacing: 8) {
                    if let picture = entry.picture {
                        zoom(picture)
                    }
                    HStack(alignment: .top, spacing: 10) {
                        if let picture = entry.picture {
                            thumbnail(picture)
                        } else if let icon = entry.appIcon {
                            Image(nsImage: icon)
                                .resizable()
                                .frame(width: 48, height: 48)
                        }
                        details(WaitingPlace.lines(for: entry.item))
                    }
                }
            }
            Text(WaitingPlace.footer(count: entries.count))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(width: Self.width + 24, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color(nsColor: .windowBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.15)))
    }

    /// The strip as large as on the screen, with a purple bar where the cursor was.
    private func zoom(_ picture: WindowPicture) -> some View {
        Image(decorative: picture.zoom, scale: 1)
            .resizable()
            .frame(width: picture.zoomSize.width, height: picture.zoomSize.height)
            .overlay(alignment: .topLeading) {
                if let caret = picture.caretInZoom {
                    Self.accent
                        .frame(width: 2, height: max(caret.height * picture.zoomSize.height, 12))
                        .offset(x: caret.minX * picture.zoomSize.width - 1, y: caret.minY * picture.zoomSize.height)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Self.accent, lineWidth: 1.5))
    }

    /// The whole window small, the strip marked in purple.
    private func thumbnail(_ picture: WindowPicture) -> some View {
        let size = Self.fitted(picture.thumbnail, in: Self.thumbnailBox)
        let area = picture.zoomInWindow
        return Image(decorative: picture.thumbnail, scale: 1)
            .resizable()
            .frame(width: size.width, height: size.height)
            .overlay(alignment: .topLeading) {
                Rectangle()
                    .strokeBorder(Self.accent, lineWidth: 1.5)
                    .frame(width: max(area.width * size.width, 6), height: max(area.height * size.height, 4))
                    .offset(x: area.minX * size.width, y: area.minY * size.height)
            }
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color.primary.opacity(0.15)))
    }

    private func details(_ lines: WaitingPlace.Lines) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(lines.place)
                .font(.callout.weight(.semibold))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Text(lines.quote)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            Text(lines.until)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// An image's size inside a box, with its proportions.
    private static func fitted(_ image: CGImage, in box: CGSize) -> CGSize {
        let width = CGFloat(max(image.width, 1))
        let height = CGFloat(max(image.height, 1))
        let scale = min(box.width / width, box.height / height)
        return CGSize(width: width * scale, height: height * scale)
    }
}
