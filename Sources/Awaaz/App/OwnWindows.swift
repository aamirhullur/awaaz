import AppKit

// ADR 0005 D4
enum OwnWindows {
    // ADR 0006 D46
    static func holdTheKeysWhileInactive() -> Bool {
        NSApplication.shared.keyWindow != nil && !NSApplication.shared.isActive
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
