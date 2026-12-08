import AppKit
import ScreenCaptureKit

/// The window where a dictation started, as it looked then: a strip around the cursor at full size, to read what was
/// being written, and the whole window small, to recognize it. In memory only, never written to disk, and only while
/// its text waits for the user.
struct WindowPicture: @unchecked Sendable {
    /// The strip around the cursor (`ZoomRegion`), at the screen's resolution.
    let zoom: CGImage
    /// The strip's size in points: shown at this size, it is as large as on the screen.
    let zoomSize: CGSize
    /// Where the cursor is in the strip (fractions of its size), if known: marked in the hint.
    let caretInZoom: CGRect?
    /// The whole window, small.
    let thumbnail: CGImage
    /// Where the strip is in the window (fractions of its size): marked on the thumbnail.
    let zoomInWindow: CGRect
}

/// Takes the picture when a dictation starts, if General → "Picture of the window in the menu bar hint" is on.
/// Needs the Screen Recording permission: without it, nothing is captured and nothing is asked during dictation.
/// Some windows can't be captured (System Settings, for instance): then there is no picture and the hint shows the
/// app's icon.
enum WindowCapture {
    static var isAllowed: Bool { CGPreflightScreenCaptureAccess() }

    /// Shows the system request the first time; macOS applies the permission after hau-di is reopened.
    @discardableResult
    static func requestAccess() -> Bool { CGRequestScreenCaptureAccess() }

    static func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    /// The thumbnail's width in pixels.
    private static let thumbnailPixelWidth = 320

    /// The app's front window (the one with the focus when the dictation starts); `field`: the focused field, for
    /// the cursor's position. nil without the permission, or if the window can't be captured.
    static func picture(of pid: pid_t, field: AXUIElement?) async -> WindowPicture? {
        guard isAllowed, let front = frontWindow(of: pid), front.frame.width > 0, front.frame.height > 0 else {
            return nil
        }
        let frame = front.frame
        // The cursor and the field, read now, in the window's points (Accessibility gives screen points).
        let caret = field.flatMap { caretRect(in: $0) }.map { $0.offsetBy(dx: -frame.minX, dy: -frame.minY) }
        let fieldFrame = field.flatMap { screenFrame(of: $0) }.map { $0.offsetBy(dx: -frame.minX, dy: -frame.minY) }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            guard let window = content.windows.first(where: { $0.windowID == front.id }) else { return nil }
            let filter = SCContentFilter(desktopIndependentWindow: window)
            let configuration = SCStreamConfiguration()
            // The whole window at the screen's resolution, without its shadow: pixels map straight to points.
            let scale = CGFloat(filter.pointPixelScale)
            configuration.width = max(1, Int(frame.width * scale))
            configuration.height = max(1, Int(frame.height * scale))
            configuration.showsCursor = false
            configuration.ignoreShadowsSingleWindow = true
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)

            let region = ZoomRegion.region(window: frame.size, caret: caret, field: fieldFrame)
            let pixelsPerPoint = CGFloat(image.width) / frame.width
            let pixels = CGRect(x: region.minX * pixelsPerPoint, y: region.minY * pixelsPerPoint,
                                width: region.width * pixelsPerPoint, height: region.height * pixelsPerPoint).integral
            guard let zoom = image.cropping(to: pixels), let thumbnail = scaled(image, width: thumbnailPixelWidth) else {
                return nil
            }
            let windowBounds = CGRect(origin: .zero, size: frame.size)
            return WindowPicture(zoom: zoom, zoomSize: region.size,
                                 caretInZoom: caret.map { ZoomRegion.unit($0, in: region) },
                                 thumbnail: thumbnail, zoomInWindow: ZoomRegion.unit(region, in: windowBounds))
        } catch {
            Log.app.error("Window picture: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// The app's front window and its frame in screen points (origin top left, as Accessibility): the window list
    /// comes front to back, and normal windows are on layer 0.
    private static func frontWindow(of pid: pid_t) -> (id: CGWindowID, frame: CGRect)? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return nil }
        for info in list {
            guard (info[kCGWindowOwnerPID as String] as? Int32) == pid, (info[kCGWindowLayer as String] as? Int) == 0,
                  let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { continue }
            return (id, frame)
        }
        return nil
    }

    /// The cursor's rectangle in screen points: the selection's bounds or, if the app gives none for an empty
    /// selection, those of the character before it.
    private static func caretRect(in field: AXUIElement) -> CGRect? {
        guard let rangeRef = FocusInspector.attribute(field, kAXSelectedTextRangeAttribute as CFString),
              CFGetTypeID(rangeRef) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        guard AXValueGetValue(rangeRef as! AXValue, .cfRange, &range) else { return nil }
        if let rect = bounds(of: range, in: field), rect.height > 0 { return rect }
        guard range.location > 0 else { return nil }
        let previous = CFRange(location: range.location - 1, length: 1)
        return bounds(of: previous, in: field).map { CGRect(x: $0.maxX, y: $0.minY, width: 1, height: $0.height) }
    }

    private static func bounds(of range: CFRange, in field: AXUIElement) -> CGRect? {
        var range = range
        guard let value = AXValueCreate(.cfRange, &range) else { return nil }
        var result: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(field, kAXBoundsForRangeParameterizedAttribute as CFString,
                                                         value, &result) == .success,
              let result, CFGetTypeID(result) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        return AXValueGetValue(result as! AXValue, .cgRect, &rect) ? rect : nil
    }

    /// An element's frame in screen points.
    private static func screenFrame(of element: AXUIElement) -> CGRect? {
        guard let positionRef = FocusInspector.attribute(element, kAXPositionAttribute as CFString),
              let sizeRef = FocusInspector.attribute(element, kAXSizeAttribute as CFString),
              CFGetTypeID(positionRef) == AXValueGetTypeID(), CFGetTypeID(sizeRef) == AXValueGetTypeID() else {
            return nil
        }
        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionRef as! AXValue, .cgPoint, &position),
              AXValueGetValue(sizeRef as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: position, size: size)
    }

    /// The image `width` pixels wide, its proportions kept.
    private static func scaled(_ image: CGImage, width: Int) -> CGImage? {
        let ratio = min(1, CGFloat(width) / CGFloat(max(image.width, 1)))
        let size = (width: max(1, Int(CGFloat(image.width) * ratio)), height: max(1, Int(CGFloat(image.height) * ratio)))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: size.width, height: size.height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: size.width, height: size.height))
        return context.makeImage()
    }
}
