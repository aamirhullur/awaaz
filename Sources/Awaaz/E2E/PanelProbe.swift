import AppKit
import AwaazMeetings
import Foundation

// ADR 0011 D384
enum PanelProbe {
    static let flag = "--e2e-panel-probe"
    static let seedFlag = "--e2e-panel-seed"
    static let assistedFlag = "--e2e-panel-assisted"
    static let seedRows = 3000

    static let file: URL? = {
        let arguments = CommandLine.arguments
        guard E2EMode.isActive, let index = arguments.firstIndex(of: PanelProbe.flag),
            arguments.indices.contains(index + 1)
        else { return nil }
        return URL(filePath: arguments[index + 1])
    }()

    static var seeds: Bool { E2EMode.isActive && CommandLine.arguments.contains(seedFlag) }

    static var assisted: Bool {
        E2EMode.isActive && CommandLine.arguments.contains(assistedFlag)
    }

    static var seedLines: [HeardLine] {
        let long = MeetingFixture.theirLines[2]
        return (0..<seedRows).map { index in
            let start = Double(index - seedRows) * 3
            let call = index.isMultiple(of: 2)
            return HeardLine(
                track: call ? .call : .you, start: start, end: start + 2, words: [],
                text: call ? "\(index + 1). \(long)" : "Yes.", level: 0.5)
        }
    }

    private static var opened = false
    private static var handle: FileHandle?
    private static var monitor: Any?
    private static var style: NSKeyValueObservation?
    private static var observers: [any NSObjectProtocol] = []
    private static weak var watched: NSScrollView?
    private static var clipY: CGFloat?

    static func note(_ what: @autoclosure () -> String) {
        guard let file else { return }
        if !opened { open(file) }
        let now = String(format: "%.4f", ProcessInfo.processInfo.systemUptime)
        let line = "A \(now) \(what()) | \(describe(NSApp.currentEvent))\n"
        try? handle?.write(contentsOf: Data(line.utf8))
    }

    static func watch(_ scroll: NSScrollView) {
        guard file != nil, scroll !== watched else { return }
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        watched = scroll
        let clip = scroll.contentView
        clip.postsBoundsChangedNotifications = true
        clipY = clip.bounds.origin.y
        note("watch scroll \(ObjectIdentifier(scroll).hashValue) clip y \(clip.bounds.origin.y)")
        styled("at watch")
        style = scroll.observe(\.scrollerStyle) { _, _ in
            MainActor.assumeIsolated { styled("changed") }
        }
        observers = [
            observe(NSScrollView.willStartLiveScrollNotification, on: scroll, "live start"),
            observe(NSScrollView.didLiveScrollNotification, on: scroll, "live scroll"),
            observe(NSScrollView.didEndLiveScrollNotification, on: scroll, "live end"),
            observe(NSView.boundsDidChangeNotification, on: clip, "clip"),
        ]
    }

    private static func observe(
        _ name: Notification.Name, on view: NSView, _ label: String
    ) -> any NSObjectProtocol {
        NotificationCenter.default.addObserver(forName: name, object: view, queue: nil) { _ in
            MainActor.assumeIsolated { noted(label) }
        }
    }

    private static func styled(_ why: String) {
        guard let scroll = watched else { return }
        let bar = scroll.verticalScroller.map { "\(type(of: $0)) width \($0.frame.width)" }
        note(
            "style \(why) \(name(scroll.scrollerStyle))"
                + " preferred \(name(NSScroller.preferredScrollerStyle))"
                + " bar \(bar ?? "none") clip width \(scroll.contentView.bounds.width)"
                + " content width \(scroll.documentView?.frame.width ?? 0)")
    }

    private static func name(_ style: NSScroller.Style) -> String {
        style == .overlay ? "overlay" : "legacy"
    }

    private static func noted(_ label: String) {
        let y = watched?.contentView.bounds.origin.y
        if label == "clip" {
            guard y != clipY else { return }
            clipY = y
        }
        note("\(label) clip y \(y.map { "\($0)" } ?? "none")")
    }

    private static func open(_ file: URL) {
        opened = true
        FileManager.default.createFile(atPath: file.path(percentEncoded: false), contents: nil)
        handle = try? FileHandle(forWritingTo: file)
        monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.scrollWheel, .leftMouseDown, .leftMouseDragged, .leftMouseUp, .keyDown]
        ) { event in
            let at = event.type == .keyDown ? "" : " at \(event.locationInWindow)"
            note("in \(name(event.type)) window \(event.windowNumber)\(at)")
            return event
        }
    }

    private static func describe(_ event: NSEvent?) -> String {
        guard let event else { return "ev none" }
        let age = Int(((ProcessInfo.processInfo.systemUptime - event.timestamp) * 1000).rounded())
        var text = "ev \(name(event.type)) age \(age) ms"
        if event.type == .scrollWheel {
            text +=
                " phase \(event.phase.rawValue) momentum \(event.momentumPhase.rawValue)"
                + " precise \(event.hasPreciseScrollingDeltas) dy \(event.scrollingDeltaY)"
        }
        return text + " buttons \(NSEvent.pressedMouseButtons)"
    }

    private static func name(_ type: NSEvent.EventType) -> String {
        switch type {
        case .scrollWheel: "scroll"
        case .leftMouseDown: "down"
        case .leftMouseDragged: "drag"
        case .leftMouseUp: "up"
        case .mouseMoved: "moved"
        case .keyDown: "key"
        case .keyUp: "keyup"
        case .appKitDefined: "appkit"
        case .systemDefined: "system"
        case .applicationDefined: "app"
        case .periodic: "periodic"
        case .mouseEntered: "entered"
        case .mouseExited: "exited"
        default: "type\(type.rawValue)"
        }
    }
}
