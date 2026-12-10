import AppKit

// ADR 0005 D4
enum OwnWindows {
    // ADR 0006 D46
    nonisolated enum KeyWindow: Sendable {
        case none
        case meetingPanel
        case other
    }

    static var keyWindow: KeyWindow {
        switch NSApplication.shared.keyWindow {
        case nil: .none
        case is MeetingWindow: .meetingPanel
        default: .other
        }
    }

    // ADR 0006 D46
    static func pressGivesWay() -> Bool {
        let panelOpen = NSApplication.shared.windows.contains {
            $0 is MeetingWindow && $0.isVisible
        }
        return pressGivesWay(panelOpen: panelOpen, keyWindow: keyWindow)
    }

    nonisolated static func pressGivesWay(panelOpen: Bool, keyWindow: KeyWindow) -> Bool {
        switch keyWindow {
        case .meetingPanel: true
        case .none: panelOpen
        case .other: false
        }
    }

    // ADR 0005 D5
    static func cover(_ point: CGPoint) -> Bool {
        let frames = NSApplication.shared.windows
            .filter { $0.isVisible && $0.isOnActiveSpace && !$0.ignoresMouseEvents }
            .map(\.frame)
        return cover(
            point, frames: frames, primaryHeight: CGDisplayBounds(CGMainDisplayID()).height)
    }

    // ADR 0005 D6
    nonisolated static func cover(
        _ point: CGPoint, frames: [CGRect], primaryHeight: CGFloat
    )
        -> Bool
    {
        let flipped = CGPoint(x: point.x, y: primaryHeight - point.y)
        return frames.contains { $0.contains(flipped) }
    }
}
