import AppKit
import ApplicationServices
import AwaazContext
import AwaazCore
import AwaazInsert
import AwaazTestSupport
import Foundation
import Testing

@testable import Awaaz

@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct PressContextBenchmark {
    static let standIn = """
        import AppKit
        let arguments = CommandLine.arguments
        func value(_ name: String) -> Int {
            guard let at = arguments.firstIndex(of: name) else { return 0 }
            return Int(arguments[at + 1]) ?? 0
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let window = NSWindow(
            contentRect: NSRect(x: 80, y: 80, width: 400, height: 300), styleMask: [.titled],
            backing: .buffered, defer: false)
        window.title = "Bench stand-in"
        let scroll = NSTextView.scrollableTextView()
        let text = scroll.documentView as! NSTextView
        let line = "the plan for the garden is set and the seeds are here\\n"
        text.string = String(repeating: line, count: value("--chars") / line.count + 1)
        text.setSelectedRange(NSRange(location: 0, length: 0))
        window.contentView = scroll
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(text)
        let busy = value("--busy")
        if busy > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                let timer = Timer(timeInterval: 0.001, repeats: true) { _ in
                    usleep(UInt32(busy) * 1000)
                }
                RunLoop.main.add(timer, forMode: .common)
            }
        }
        app.activate()
        app.run()
        """

    static func buildStandIn(in directory: URL) throws -> URL {
        let bundle = directory.appending(path: "Bench.app")
        let programs = bundle.appending(path: "Contents/MacOS")
        try FileManager.default.createDirectory(at: programs, withIntermediateDirectories: true)
        let source = directory.appending(path: "main.swift")
        try standIn.write(to: source, atomically: true, encoding: .utf8)
        let plist: NSDictionary = [
            "CFBundleExecutable": "Bench", "CFBundleIdentifier": "com.razah.awaaz.bench.front",
            "CFBundlePackageType": "APPL", "NSPrincipalClass": "NSApplication",
        ]
        try plist.write(to: bundle.appending(path: "Contents/Info.plist"))
        let compiler = Process()
        compiler.executableURL = URL(filePath: "/usr/bin/xcrun")
        compiler.arguments = [
            "swiftc", "-O", source.path, "-o", programs.appending(path: "Bench").path,
        ]
        try compiler.run()
        compiler.waitUntilExit()
        #expect(compiler.terminationStatus == 0)
        return bundle
    }

    static func characters() -> Int {
        guard let app = AccessibilityStart.focusedApp() else { return -1 }
        var value: CFTypeRef?
        guard
            AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &value)
                == .success,
            let value, CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return -1 }
        let element = value as! AXUIElement
        var count: CFTypeRef?
        guard
            AXUIElementCopyAttributeValue(
                element, kAXNumberOfCharactersAttribute as CFString, &count) == .success
        else { return -1 }
        return (count as? NSNumber)?.intValue ?? -1
    }

    static let apps: [(name: String, chars: Int, busy: Int)] = [
        ("idle app, 1k characters", 1_000, 0), ("100k characters", 100_000, 0),
        ("1M characters", 1_000_000, 0), ("4M characters", 4_000_000, 0),
        ("app busy in 20 ms pieces", 1_000, 20), ("app busy in 100 ms pieces", 1_000, 100),
        ("app busy in 180 ms pieces", 1_000, 180), ("app hung", 1_000, 60_000),
    ]

    @Test func thePressReadsTheAppInFront() async throws {
        print("BENCH accessibility trusted: \(AXIsProcessTrusted())")
        let directory = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-press-bench-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let bundle = try Self.buildStandIn(in: directory)
        for (name, chars, busy) in Self.apps {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            configuration.createsNewApplicationInstance = true
            configuration.arguments = ["--chars", "\(chars)", "--busy", "\(busy)"]
            let front = try await NSWorkspace.shared.openApplication(
                at: bundle, configuration: configuration)
            let opened = PressBenchmark.now()
            defer { front.forceTerminate() }
            var ready = false
            while !ready, PressBenchmark.now() - opened < 10_000_000_000 {
                ready =
                    AccessibilityStart.lookUpFocusedPID() == front.processIdentifier
                    && Self.characters() >= chars
                await Task.yield()
            }
            print("BENCH \(name): stand-in in front \(ready)")
            guard ready else { continue }
            while busy > 0, PressBenchmark.now() - opened < 6_000_000_000 { await Task.yield() }
            Self.measure(name, pid: front.processIdentifier, runs: busy > 0 ? 5 : 15)
        }
    }

    static func measure(_ name: String, pid: pid_t, runs: Int) {
        let focus = AccessibilityFocusReader()
        let reader = SystemAccessibility()
        let context = ContextCapture(focus: { focus.snapshot() })
        let work: [(String, () -> Void)] = [
            ("context read of a press", { _ = context.snapshot(clipboardSince: nil) }),
            ("  focus", { _ = focus.snapshot() }),
            ("  window title", { _ = reader.windowTitle(pid: pid) }),
            ("  field text", { _ = reader.focusedText() }),
            ("only which app has the focus", { _ = AccessibilityStart.lookUpFocusedPID() }),
            ("only the number of characters", { _ = characters() }),
        ]
        let read = context.snapshot(clipboardSince: nil)
        print(
            "BENCH \(name): read focus \(read.focus != nil), title \(read.windowTitle != nil), field text \(read.fieldText?.count ?? -1)"
        )
        for (part, body) in work {
            var times: [UInt64] = []
            for _ in 0..<runs {
                let began = PressBenchmark.now()
                body()
                times.append(PressBenchmark.now() - began)
            }
            PressBenchmark.report("\(name): \(part)", times)
        }
    }
}
