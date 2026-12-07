import AppKit
import CoreGraphics
import Foundation
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

// ADR 0013 D166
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

    static var string: String? {
        NSPasteboard.general.string(forType: .string)
    }

    // ADR 0013 D167
    static var changeCount: Int {
        NSPasteboard.general.changeCount
    }

    // ADR 0013 D168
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

// ADR 0013 D169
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
            // ADR 0013 D342
            event.setIntegerValueField(.eventSourceUserData, value: Presence.marker)
            event.postToPid(pid)
        }
    }
}

// ADR 0013 D170
nonisolated enum SystemFocus {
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

    // ADR 0013 D171
    static var fullScreenApp: String? {
        // ADR 0013 D334
        if let app = ProcessInfo.processInfo.environment["AWAAZ_E2E_FULL_SCREEN_APP"], !app.isEmpty
        {
            return app
        }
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

// ADR 0013 D172
nonisolated enum Screenshot {
    // ADR 0013 D173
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

    // ADR 0013 D174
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
