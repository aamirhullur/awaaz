import AppKit
import CoreGraphics
import Foundation
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

/// The general pasteboard as it was before the app under test copied something, put back
/// afterwards: the pasteboard is the person's, not the test's. The tests only read it; the one
/// write is the restore, and only while the pasteboard still holds what the app copied, so
/// anything the person copied meanwhile stays.
@MainActor
struct ClipboardGuard {
    private let items: [[NSPasteboard.PasteboardType: Data]]

    init() {
        items = (NSPasteboard.general.pasteboardItems ?? []).map { item in
            var data: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                data[type] = item.data(forType: type)
            }
            return data
        }
    }

    /// The plain text on the pasteboard now.
    static var string: String? {
        NSPasteboard.general.string(forType: .string)
    }

    /// The pasteboard's change count, which moves on every write.
    static var changeCount: Int {
        NSPasteboard.general.changeCount
    }

    /// Puts the saved items back, only while the pasteboard holds `copied`, the text the app
    /// under test put there.
    func restore(ifHolding copied: String) {
        let pasteboard = NSPasteboard.general
        guard pasteboard.string(forType: .string) == copied else { return }
        pasteboard.clearContents()
        let restored = items.map { saved in
            let item = NSPasteboardItem()
            for (type, data) in saved {
                item.setData(data, forType: type)
            }
            return item
        }
        if !restored.isEmpty {
            pasteboard.writeObjects(restored)
        }
    }
}

/// Key presses posted straight to one process with `CGEvent.postToPid`, so they reach the app
/// under test and nothing else, whatever is in front. Nothing here posts to the HID or session
/// event tap. A process that is not the active app may drop them (it has no key window), so
/// every test that uses them carries `.keysToProcess` and skips when they do not arrive.
nonisolated enum Keyboard {
    static let returnKey: CGKeyCode = 36
    static let tab: CGKeyCode = 48
    static let escape: CGKeyCode = 53
    static let delete: CGKeyCode = 51
    static let downArrow: CGKeyCode = 125
    static let upArrow: CGKeyCode = 126

    static func press(_ key: CGKeyCode, flags: CGEventFlags = [], to pid: pid_t) {
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: down)
            else { continue }
            event.flags = flags
            event.postToPid(pid)
        }
    }
}

/// The app with the keyboard focus, asked of Accessibility's system-wide element, which reads
/// the window server live rather than a cached notification.
nonisolated enum SystemFocus {
    /// The process id of the app in front, nil when Accessibility does not say.
    static var frontPID: pid_t? {
        var value: AnyObject?
        guard
            AXUIElementCopyAttributeValue(
                AXUIElementCreateSystemWide(), "AXFocusedApplication" as CFString, &value)
                == .success,
            let value, CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(value as! AXUIElement, &pid) == .success else { return nil }
        return pid
    }

    /// The name of the app in front when its focused window is full screen, nil otherwise.
    /// Accessibility lists only the windows on the Space in front, and macOS shows another
    /// app's window on a full-screen app's Space only above it, on the person's screen, so no
    /// window journey can run then.
    static var fullScreenApp: String? {
        guard let front = NSWorkspace.shared.frontmostApplication else { return nil }
        var window: AnyObject?
        guard
            AXUIElementCopyAttributeValue(
                AXUIElementCreateApplication(front.processIdentifier),
                kAXFocusedWindowAttribute as CFString, &window) == .success,
            let window, CFGetTypeID(window) == AXUIElementGetTypeID()
        else { return nil }
        var value: AnyObject?
        guard
            AXUIElementCopyAttributeValue(
                window as! AXUIElement, "AXFullScreen" as CFString, &value) == .success,
            (value as? Bool) == true
        else { return nil }
        return front.localizedName ?? "the app in front"
    }
}

/// Window screenshots through ScreenCaptureKit, of one window by its window server id: the
/// window is read whatever covers it, so nothing comes to the front to be captured, and nothing
/// else on the screen is in the picture.
nonisolated enum Screenshot {
    /// The window server's id for the window of `pid` at `frame`, at any level: the pill
    /// floats above the normal windows.
    static func windowID(pid: pid_t, frame: CGRect) -> CGWindowID? {
        guard
            let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID)
                as? [[String: Any]]
        else { return nil }
        let candidates = list.compactMap { info -> (id: CGWindowID, bounds: CGRect)? in
            guard (info[kCGWindowOwnerPID as String] as? pid_t) == pid,
                let id = info[kCGWindowNumber as String] as? CGWindowID,
                let dictionary = info[kCGWindowBounds as String] as? NSDictionary,
                let bounds = CGRect(dictionaryRepresentation: dictionary as CFDictionary)
            else { return nil }
            return (id, bounds)
        }
        let close = candidates.filter {
            abs($0.bounds.minX - frame.minX) < 2 && abs($0.bounds.minY - frame.minY) < 2
                && abs($0.bounds.width - frame.width) < 2
        }
        return close.first?.id
    }

    /// Whether `pid` has a window the window server knows but is not showing, as it does for
    /// a window opened on a desktop Space while a full-screen app's Space is in front.
    static func hasWindowOffScreen(pid: pid_t) -> Bool {
        guard
            let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID)
                as? [[String: Any]]
        else { return false }
        return list.contains { info in
            (info[kCGWindowOwnerPID as String] as? pid_t) == pid
                && (info[kCGWindowLayer as String] as? Int) == 0
                && (info[kCGWindowIsOnscreen as String] as? Bool) != true
        }
    }

    /// Captures window `id` into a PNG at `url`, at the screen's pixel scale, without its
    /// shadow or the pointer.
    static func capture(windowID id: CGWindowID, to url: URL) async throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let content = try await SCShareableContent.excludingDesktopWindows(
            false, onScreenWindowsOnly: false)
        guard let window = content.windows.first(where: { $0.windowID == id }) else {
            throw E2EError("no window \(id) to capture")
        }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let info = SCShareableContent.info(for: filter)
        let scale = CGFloat(info.pointPixelScale)
        let configuration = SCStreamConfiguration()
        configuration.width = Int((info.contentRect.width * scale).rounded())
        configuration.height = Int((info.contentRect.height * scale).rounded())
        configuration.showsCursor = false
        configuration.ignoreShadowsSingleWindow = true
        let image = try await SCScreenshotManager.captureImage(
            contentFilter: filter, configuration: configuration)
        guard
            let destination = CGImageDestinationCreateWithURL(
                url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw E2EError("cannot write \(url.lastPathComponent)") }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw E2EError("cannot write \(url.lastPathComponent)")
        }
    }
}
