import AppKit
import SwiftUI

// ADR 0011 D441
struct MiniPillTrace: View {
    let levels: LevelHistory
    let style: TraceStyle
    let isLive: Bool
    @State private var isSeen = true

    var body: some View {
        TraceView(
            levels: levels, style: style, slotWidth: Brand.MiniPill.traceWidth,
            isRunning: isLive && (!BenchSwitch.shared.hidden || isSeen || style == .draining)
        )
        .onReceive(
            NotificationCenter.default.publisher(
                for: NSWindow.didChangeOcclusionStateNotification)
        ) { change in
            guard let window = change.object as? NSWindow,
                window.identifier?.rawValue.hasPrefix(WindowID.main) == true
            else { return }
            isSeen = window.occlusionState.contains(.visible)
        }
    }
}
