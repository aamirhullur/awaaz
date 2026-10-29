import AppKit

/// Awaaz's own windows at a point, asked before every Accessibility hit test. The hit test is
/// system wide, and when awaaz's own window is at the point the system answers it inside this
/// process, on the calling thread: off the main thread, where SwiftUI's accessibility then runs
/// main actor code and traps (2026-10-28: Awaaz crashed twice landing a take with the pointer
/// on its own window). So a point one of them covers is never hit tested; there is no box of
/// another app there to find anyway.
enum OwnWindows {
    /// Whether a visible awaaz window on this Space that takes the mouse covers `point`, in
    /// Accessibility coordinates. A click-through window, the carry ring's, is passed over by
    /// the hit test as by a click, so it covers nothing.
    static func cover(_ point: CGPoint) -> Bool {
        let frames = NSApplication.shared.windows
            .filter { $0.isVisible && $0.isOnActiveSpace && !$0.ignoresMouseEvents }
            .map(\.frame)
        return cover(
            point, frames: frames, primaryHeight: CGDisplayBounds(CGMainDisplayID()).height)
    }

    /// Whether any of `frames`, in AppKit screen coordinates (from the bottom left of the
    /// primary display), covers `point`, in Accessibility's (from its top left).
    nonisolated static func cover(
        _ point: CGPoint, frames: [CGRect], primaryHeight: CGFloat
    )
        -> Bool
    {
        let flipped = CGPoint(x: point.x, y: primaryHeight - point.y)
        return frames.contains { $0.contains(flipped) }
    }
}
