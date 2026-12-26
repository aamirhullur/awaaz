import AppKit
import ApplicationServices
import AwaazCore
import Foundation
import Synchronization
import Testing

@testable import AwaazContext
@testable import AwaazInsert

@Suite(
    .serialized,
    .enabled(
        if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"
            && ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true"))
struct OtherAppsBenchmark {
    @Test func watchRequestsPerKey() {
        for takes in [1, 2, 5, 10, 20] {
            let harness = SlowHarness(takes: takes)
            harness.field.reset()
            let keys = 20
            for index in 0..<keys { harness.type(at: 3 + index) }
            let perKey = Double(harness.field.requests) / Double(keys)
            harness.field.reset()
            for _ in 0..<4 { harness.tick() }
            let perSecond = harness.field.requests
            harness.field.reset()
            harness.engine.takeWillStart()
            let atPress = harness.field.requests
            say(
                "BENCH watch requests, \(takes) takes in one field: per key \(perKey), "
                    + "per idle second \(perSecond), at the next press \(atPress), "
                    + "alive \(harness.engine.watchCount)")
        }
    }

    @Test func watchTimePerKeyWithSlowApps() {
        for delay in [0.0001, 0.001, 0.01] {
            for takes in [1, 5, 10] {
                let harness = SlowHarness(takes: takes)
                harness.field.delay = delay
                var times: [Double] = []
                for index in 0..<8 {
                    times.append(Self.time { harness.type(at: 3 + index) })
                }
                Self.report(
                    "watch per key, app answers in \(delay * 1000) ms, \(takes) takes", times)
            }
        }
    }

    @Test func pureCodeOnLargeFields() {
        let pasted = "The plan for the week is ready to read. "
        for size in [1_000, 10_000, 20_000] {
            let value = Self.text(size) + pasted
            let anchor = value.utf16.count
            Self.report(
                "locate a paste in \(size) units",
                Self.times(20) { _ = FieldText.locate(pasted, in: value, near: [anchor, anchor]) })
        }
        for size in [10_000, 100_000, 1_000_000, 2_000_000] {
            let value = Self.text(size) + pasted
            Self.report(
                "characters of the field text counted, \(size)",
                Self.times(10) { _ = value.count < ContextCapture.fieldTextLimit })
            Self.report(
                "undo range in \(size)",
                Self.times(10) {
                    _ = UndoPolicy.range(of: pasted, in: value, anchor: value.utf16.count)
                })
        }
    }

    @Test func realTextEdit() async throws {
        say("BENCH accessibility trusted: \(AXIsProcessTrusted())")
        for size in [1_000, 10_000, 100_000, 1_000_000] {
            let file = try Self.file("note-\(size).txt", Self.text(size))
            guard
                let app = await Self.open(
                    [file], bundle: "com.apple.TextEdit",
                    arguments: ["-ApplePersistenceIgnoreState", "YES"])
            else { continue }
            await Self.measure("TextEdit \(size)", app)
            if size == 10_000 { await Self.measureStopped("TextEdit", app) }
            await Self.close(app)
        }
    }

    @Test @MainActor func realClipboard() async throws {
        let sizes = [(1280, 800), (2560, 1440), (3840, 2160), (5120, 2880)]
        let writer = GeneralPasteboardWriter()
        try await Self.copy("pb.setStringForType('a short line', 'public.utf8-plain-text')")
        await Self.measurePaste("short text", writer)
        for (width, height) in sizes {
            let file = Self.folder.appending(path: "picture-\(width).tiff")
            try Self.picture(width, height).write(to: file)
            try await Self.copy(
                "pb.writeObjects($([$.NSImage.alloc.initWithContentsOfFile('\(file.path)')]))")
            await Self.measurePaste("picture \(width)x\(height)", writer)
        }
    }

    @Test(arguments: ["com.google.Chrome"])
    func caretRequests(bundle: String) async throws {
        let native = bundle == "com.apple.TextEdit"
        for shape in native ? ["plain"] : ["one text", "paragraphs", "text area"] {
            for size in native ? [10_000, 1_000_000] : [1_000, 10_000, 50_000] {
                let name = shape.replacing(" ", with: "-") + "-\(size)"
                let file =
                    native
                    ? try Self.file("\(name).txt", Self.text(size))
                    : try Self.file("\(name).html", Self.page(shape, size))
                guard
                    let app = await Self.open(
                        [file], bundle: bundle,
                        arguments: native ? ["-ApplePersistenceIgnoreState", "YES"] : Self.chrome)
                else { return }
                await Self.measureCaret("\(bundle) \(shape) \(size)", app)
                await Self.close(app)
            }
        }
    }

    @Test(arguments: ["com.apple.Safari", "com.google.Chrome"])
    func realPages(bundle: String) async throws {
        do {
            for size in [1_000, 10_000, 100_000, 1_000_000] {
                let page = """
                    <!doctype html><title>Field</title><body><div id=f contenteditable
                    style="height:300px;overflow:auto">\(Self.text(size))</div><script>
                    const f=document.getElementById('f');function g(){f.focus();
                    const s=getSelection();s.selectAllChildren(f);s.collapseToEnd()}
                    g();addEventListener('focus',g)</script>
                    """
                let file = try Self.file("page-\(size).html", page)
                guard let app = await Self.open([file], bundle: bundle, arguments: Self.chrome)
                else { break }
                await Self.measure("\(bundle) \(size)", app)
                await Self.close(app)
            }
            let tabs = try (0..<60).map {
                try Self.file("tab-\($0).html", "<!doctype html><title>Tab \($0)</title><p>Tab")
            }
            guard let app = await Self.open(tabs, bundle: bundle, arguments: Self.chrome) else {
                return
            }
            await Self.measureSite("\(bundle) 60 tabs", app)
            await Self.close(app)
        }
    }
}

extension OtherAppsBenchmark {
    static let chrome = [
        "--use-mock-keychain", "--password-store=basic", "--no-first-run",
        "--no-default-browser-check", "--force-renderer-accessibility",
        "--user-data-dir=\(folder.appending(path: "chrome").path)",
    ]

    static let folder: URL = {
        let folder = URL.temporaryDirectory.appending(path: "other-apps-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }()

    static func file(_ name: String, _ text: String) throws -> URL {
        let file = folder.appending(path: name)
        try Data(text.utf8).write(to: file)
        return file
    }

    static func text(_ size: Int) -> String {
        let line = "Bring the blue folder to the desk and ask for the short list, please.\n"
        return String(String(repeating: line, count: size / line.utf8.count + 1).prefix(size))
    }

    static func time(_ work: () -> Void) -> Double {
        let start = DispatchTime.now().uptimeNanoseconds
        work()
        return Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
    }

    static func times(_ count: Int, _ work: () -> Void) -> [Double] {
        var times: [Double] = []
        while times.count < count, times.count < 3 || times.reduce(0, +) < 1500 {
            times.append(time(work))
        }
        return times
    }

    static func report(_ name: String, _ times: [Double]) {
        let sorted = times.sorted()
        say(
            "BENCH \(name): median \(String(format: "%.3f", sorted[sorted.count / 2])) ms, "
                + "worst \(String(format: "%.3f", sorted[sorted.count - 1])) ms, n \(sorted.count)")
    }

    static func open(
        _ files: [URL], bundle: String, arguments: [String]
    ) async -> NSRunningApplication? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else {
            say("BENCH \(bundle): not installed")
            return nil
        }
        let how = NSWorkspace.OpenConfiguration()
        how.arguments = arguments
        how.activates = true
        do {
            let app = try await NSWorkspace.shared.open(
                files, withApplicationAt: url, configuration: how)
            try await Task.sleep(for: .seconds(6))
            app.activate(options: [])
            try await Task.sleep(for: .seconds(1))
            return app
        } catch {
            say("BENCH \(bundle): did not open: \(error)")
            return nil
        }
    }

    static func close(_ app: NSRunningApplication) async {
        app.forceTerminate()
        try? await Task.sleep(for: .seconds(2))
    }

    static func on(_ pid: pid_t, _ work: @escaping @Sendable () -> Void) async {
        await Blocking.run { AccessibilityStart.$focusedPID.withValue(pid) { work() } }
    }

    static func measure(_ name: String, _ app: NSRunningApplication) async {
        let pid = app.processIdentifier
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
        await on(pid) {
            let reader = AccessibilityFocusReader()
            _ = reader.snapshot()
            usleep(500_000)
            guard let element = AccessibilityFocusReader.focusedUIElement(),
                let field = AccessibilityWatchedField(element)
            else {
                say("BENCH \(name): nothing focused, in front \(front)")
                return
            }
            let role = AccessibilityFocusReader.string(element, kAXRoleAttribute) ?? "none"
            let length = (try? field.value().utf16.count) ?? -1
            guard time({ _ = reader.snapshot() }) < 1000 else {
                say("BENCH \(name): answers too slowly to measure")
                return
            }
            say("BENCH \(name): role \(role), value \(length) units, in front \(front)")
            let system = SystemAccessibility()
            let capture = Self.capture(pid, reader)
            report(
                "\(name), the read at the press",
                times(30) { _ = capture.snapshot(clipboardSince: nil) })
            report("\(name), focus snapshot", times(30) { _ = reader.snapshot() })
            report("\(name), focused text", times(30) { _ = system.focusedText() })
            report("\(name), window title", times(30) { _ = system.windowTitle(pid: pid) })
            report("\(name), surroundings", times(30) { _ = reader.surroundings() })
            report(
                "\(name), the reads before the paste",
                times(30) {
                    _ = reader.snapshot()
                    _ = reader.surroundings()
                })
            report("\(name), value alone", times(30) { _ = try? field.value() })
            report("\(name), one small request", times(30) { _ = field.isSecure() })
            report("\(name), length", times(30) { _ = try? field.characterCount() })
            report("\(name), 100 units", times(30) { _ = try? field.string(in: 0..<100) })
            report("\(name), candidate press read", times(30) { leanPress(pid) })
            report("\(name), candidate reads before the paste", times(30) { leanPaste() })
            report("\(name), window text", times(5) { _ = system.windowText(pid: pid) })
        }
        await measureSite(name, app)
    }

    static func page(_ shape: String, _ size: Int) -> String {
        let text = Self.text(size)
        let lines = text.split(separator: "\n").map { "<div>\($0)</div>" }.joined()
        let style = "style=\"width:600px;height:300px;overflow:auto\""
        let field =
            switch shape {
            case "text area": "<textarea id=f \(style)>\(text)</textarea>"
            case "paragraphs": "<div id=f contenteditable \(style)>\(lines)</div>"
            default: "<div id=f contenteditable \(style)>\(text)</div>"
            }
        return """
            <!doctype html><title>Field</title><body>\(field)<script>
            const f=document.getElementById('f');function g(){f.focus();
            if(f.value!==undefined){f.setSelectionRange(f.value.length,f.value.length);return}
            const s=getSelection();s.selectAllChildren(f);s.collapseToEnd()}
            g();addEventListener('focus',g)</script>
            """
    }

    static func measureCaret(_ name: String, _ app: NSRunningApplication) async {
        let pid = app.processIdentifier
        await on(pid) {
            let reader = AccessibilityFocusReader()
            _ = reader.snapshot()
            usleep(500_000)
            guard let element = AccessibilityFocusReader.focusedUIElement(),
                let field = AccessibilityWatchedField(element)
            else {
                say("BENCH \(name): nothing focused")
                return
            }
            let length = (try? field.value().utf16.count) ?? 0
            var end = CFRange(location: length, length: 0)
            if let value = AXValueCreate(.cfRange, &end), field.selection()?.lowerBound == 0 {
                AXUIElementSetAttributeValue(
                    element, kAXSelectedTextRangeAttribute as CFString, value)
            }
            let caret = field.selection()?.lowerBound ?? -1
            let role = AccessibilityFocusReader.string(element, kAXRoleAttribute) ?? "none"
            say("BENCH \(name): role \(role), \(length) units, caret \(caret)")
            func rested(_ work: () -> Void) -> [Double] {
                var times: [Double] = []
                while times.count < 7, times.count < 3 || times.reduce(0, +) < 1000 {
                    var waits = 0
                    while time({ _ = field.isSecure() }) > 20, waits < 40 {
                        usleep(100_000)
                        waits += 1
                    }
                    if waits == 40 {
                        say("BENCH \(name): the app stayed busy")
                        break
                    }
                    times.append(time(work))
                }
                return times.isEmpty ? [-1] : times
            }
            for request in [
                kAXValueAttribute, kAXSelectedTextRangeAttribute, kAXRoleAttribute,
                kAXSubroleAttribute, kAXPositionAttribute, kAXSizeAttribute,
                kAXSelectedTextAttribute,
            ] {
                report(
                    "\(name), \(request)",
                    rested { _ = AccessibilityFocusReader.attribute(element, request) })
            }
            report(
                "\(name), settable value",
                rested { _ = AccessibilityFocusReader.isSettable(element, kAXValueAttribute) })
            report(
                "\(name), settable selected text",
                rested {
                    _ = AccessibilityFocusReader.isSettable(element, kAXSelectedTextAttribute)
                }
            )
            for (place, offset) in [("start", 0), ("middle", caret / 2), ("caret", caret)] {
                var found: CGRect?
                report(
                    "\(name), caret bounds at the \(place)",
                    rested { found = AccessibilityFocusReader.bounds(element, at: offset) })
                say("BENCH \(name), caret bounds at the \(place): \(String(describing: found))")
            }
            var patient: CGRect?
            AXUIElementSetMessagingTimeout(element, 8)
            report(
                "\(name), caret bounds at the caret, waited out",
                [time { patient = AccessibilityFocusReader.bounds(element, at: caret) }])
            AXUIElementSetMessagingTimeout(element, AccessibilityFocusReader.messagingTimeout)
            say("BENCH \(name), waited out: \(String(describing: patient))")
            var marked: CGRect?
            report("\(name), caret bounds by marker", rested { marked = markerBounds(element) })
            say("BENCH \(name), by marker: \(String(describing: marked))")
            let capture = Self.capture(pid, reader)
            report(
                "\(name), the read at the press",
                rested { _ = capture.snapshot(clipboardSince: nil) })
            report(
                "\(name), the reads before the paste",
                rested {
                    _ = reader.snapshot()
                    _ = reader.surroundings()
                })
            let boundless = ContextCapture(
                focus: { withoutBounds() }, reader: OneApp(pid: pid),
                clipboard: ClipboardWatcher(pasteboard: NoPasteboard()))
            report(
                "\(name), candidate press read, same but no caret bounds",
                rested { _ = boundless.snapshot(clipboardSince: nil) })
            report(
                "\(name), candidate reads before the paste, same but no caret bounds",
                rested {
                    _ = withoutBounds()
                    _ = reader.surroundings()
                })
        }
    }

    static func withoutBounds() -> FocusSnapshot? {
        guard let element = AccessibilityFocusReader.focusedUIElement() else { return nil }
        let value: FocusedElement.Value =
            switch AccessibilityFocusReader.attribute(element, kAXValueAttribute) {
            case nil: .none
            case is String: .text
            default: .other
            }
        return FocusedElement(
            pid: AccessibilityLandingFinder.owner(of: element) ?? 0,
            role: AccessibilityFocusReader.string(element, kAXRoleAttribute),
            subrole: AccessibilityFocusReader.string(element, kAXSubroleAttribute), value: value,
            isValueSettable: AccessibilityFocusReader.isSettable(element, kAXValueAttribute),
            isSelectedTextSettable: AccessibilityFocusReader.isSettable(
                element, kAXSelectedTextAttribute),
            caret: AccessibilityFocusReader.caret(element),
            frame: AccessibilityFocusReader.frame(element), caretFrame: nil
        ).snapshot
    }

    static func markerBounds(_ element: AXUIElement) -> CGRect? {
        guard
            let range = AccessibilityFocusReader.attribute(element, "AXSelectedTextMarkerRange")
        else { return nil }
        var value: CFTypeRef?
        guard
            AXUIElementCopyParameterizedAttributeValue(
                element, "AXBoundsForTextMarkerRange" as CFString, range, &value) == .success,
            let value, CFGetTypeID(value) == AXValueGetTypeID()
        else { return nil }
        var rect = CGRect.zero
        AXValueGetValue(unsafeDowncast(value, to: AXValue.self), .cgRect, &rect)
        return rect
    }

    static func capture(_ pid: pid_t, _ reader: AccessibilityFocusReader) -> ContextCapture {
        ContextCapture(
            focus: { reader.snapshot() }, reader: OneApp(pid: pid),
            clipboard: ClipboardWatcher(pasteboard: NoPasteboard()))
    }

    static func measureSite(_ name: String, _ app: NSRunningApplication) async {
        let pid = app.processIdentifier
        await on(pid) {
            let finder = AccessibilityLandingFinder()
            say("BENCH \(name): site \(finder.site(in: pid) == nil ? "none" : "found")")
            report("\(name), site", times(5) { _ = finder.site(in: pid) })
            report("\(name), print of the box", times(10) { _ = finder.focusedPrint() })
        }
    }

    static func measureStopped(_ name: String, _ app: NSRunningApplication) async {
        let pid = app.processIdentifier
        guard Darwin.kill(pid, SIGSTOP) == 0 else { return }
        await on(pid) {
            let reader = AccessibilityFocusReader()
            let capture = Self.capture(pid, reader)
            report(
                "\(name) stopped, the read at the press",
                times(3) { _ = capture.snapshot(clipboardSince: nil) })
            report("\(name) stopped, focus snapshot", times(3) { _ = reader.snapshot() })
        }
        _ = Darwin.kill(pid, SIGCONT)
        try? await Task.sleep(for: .seconds(1))
    }

    static func leanPress(_ pid: pid_t) {
        lean([
            kAXRoleAttribute, kAXSubroleAttribute, kAXSelectedTextRangeAttribute,
            kAXPositionAttribute, kAXSizeAttribute, kAXSelectedTextAttribute,
            kAXNumberOfCharactersAttribute,
        ])
        _ = SystemAccessibility().windowTitle(pid: pid)
    }

    static func leanPaste() {
        let element = lean([
            kAXRoleAttribute, kAXSubroleAttribute, kAXSelectedTextRangeAttribute,
            kAXPositionAttribute, kAXSizeAttribute, kAXNumberOfCharactersAttribute,
        ])
        guard let element, let field = AccessibilityWatchedField(element) else { return }
        _ = try? field.string(in: 0..<4)
    }

    @discardableResult
    static func lean(_ names: [String]) -> AXUIElement? {
        guard let element = AccessibilityFocusReader.focusedUIElement() else { return nil }
        var values: CFArray?
        _ = AXUIElementCopyMultipleAttributeValues(element, names as CFArray, [], &values)
        _ = AccessibilityFocusReader.isSettable(element, kAXValueAttribute)
        _ = AccessibilityFocusReader.isSettable(element, kAXSelectedTextAttribute)
        _ = AccessibilityFocusReader.bounds(element, at: 0)
        return element
    }

    static func picture(_ width: Int, _ height: Int) throws -> Data {
        let image = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: width * 4, bitsPerPixel: 32))
        let bytes = try #require(image.bitmapData)
        var seed: UInt32 = 1
        for index in 0..<(width * height * 4) {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            bytes[index] = index % 4 == 3 ? 255 : UInt8(truncatingIfNeeded: seed >> 28)
        }
        return try #require(image.tiffRepresentation)
    }

    static func copy(_ script: String) async throws {
        let child = Process()
        child.executableURL = URL(filePath: "/usr/bin/osascript")
        child.arguments = [
            "-l", "JavaScript", "-e",
            "ObjC.import('AppKit'); const pb = $.NSPasteboard.generalPasteboard; pb.clearContents; \(script); 'done'",
        ]
        let (ended, end) = AsyncStream<Void>.makeStream()
        child.terminationHandler = { _ in end.finish() }
        try child.run()
        for await _ in ended {}
    }

    @MainActor static func measurePaste(_ name: String, _ writer: GeneralPasteboardWriter) async {
        report("clipboard \(name), first save after the copy", times(1) { _ = writer.contents() })
        let saved = writer.contents()
        let types = saved.items.first?.map { "\($0.key) \($0.value.count)" }.sorted() ?? []
        say(
            "BENCH clipboard \(name): \(saved.items.count) items, \(types.joined(separator: ", "))")
        report("clipboard \(name), saved before the paste", times(7) { _ = writer.contents() })
        report("clipboard \(name), put back", times(7) { _ = try? writer.write(saved) })
        var pastes: [Double] = []
        for _ in 0..<7 {
            _ = try? writer.write(saved)
            let paster = Paster(
                events: FakeKeyEvents(log: ActionLog()), pasteboard: writer,
                restoreDelay: .milliseconds(20))
            pastes.append(
                time { _ = try? paster.paste("A line to paste.", context: TakeContext()) })
            try? await Task.sleep(for: .milliseconds(600))
        }
        report("clipboard \(name), whole paste call", pastes)
        report(
            "clipboard \(name), candidate with the save already made",
            times(7) {
                _ = writer.changeCount
                _ = try? writer.write(.text("A line to paste."))
            })
    }
}

private func say(_ line: String) {
    print(line)
    guard let file = fopen("numbers.log", "a") else { return }
    fputs(line + "\n", file)
    fclose(file)
}

private struct OneApp: AccessibilityReading {
    let pid: pid_t
    var system = SystemAccessibility()

    func frontmostApp() -> FrontmostApp? {
        _ = system.frontmostApp()
        return FrontmostApp(bundleID: "com.example.notes", name: "Notes", pid: pid)
    }
    func windowTitle(pid: pid_t) -> String? { system.windowTitle(pid: pid) }
    func focusedText() -> FocusedText { system.focusedText() }
}

private struct NoPasteboard: PasteboardReading {
    var changeCount: Int { 0 }
    func string() -> String? { nil }
}

private final class SlowField: WatchableField {
    let base = FakeField()
    var pid: pid_t { base.pid }
    var delay = 0.0
    private(set) var requests = 0

    func reset() { requests = 0 }

    private func ask(_ count: Int = 1) {
        requests += count
        if delay > 0 { usleep(UInt32(Double(count) * delay * 1_000_000)) }
    }

    func isSame(as other: any WatchableField) -> Bool { other === self }
    func characterCount() throws(FieldReadError) -> Int {
        ask()
        return try base.characterCount()
    }
    func string(in range: Range<Int>) throws(FieldReadError) -> String {
        ask()
        return try base.string(in: range)
    }
    func value() throws(FieldReadError) -> String {
        ask()
        return try base.value()
    }
    func selection() -> Range<Int>? {
        ask()
        return base.selection()
    }
    func isSecure() -> Bool {
        ask()
        return false
    }
    func isComposing() -> Bool {
        ask(2)
        return false
    }
    func isFocused() -> Bool {
        ask()
        return true
    }
    func classNames() -> [String] {
        ask(8)
        return []
    }
}

private final class SlowSystem: FieldWatchSystem {
    let field: SlowField
    var handler: ((FieldEvent) -> Void)?

    init(_ field: SlowField) { self.field = field }

    func focusedField() -> (any WatchableField)? { field }
    func frontmostPID() -> pid_t? { field.pid }
    func observe(_ field: any WatchableField) -> Bool { true }
    func unobserve(_ field: any WatchableField) {}
}

private final class SlowHarness {
    let field = SlowField()
    let clock = FakeInputClock()
    let engine: FieldWatchEngine

    init(takes: Int) {
        engine = FieldWatchEngine(system: SlowSystem(field), clock: clock) { _ in }
        for index in 0..<takes {
            let text = "Take \(index) says bring the blue folder. "
            let offset = field.base.text.utf16.count
            engine.ownWrite(pid: field.pid, at: clock.now)
            field.base.insert(text, at: offset)
            engine.begin(
                Receipt(
                    bundleID: "com.example.notes", text: text,
                    anchorCaret: offset + text.utf16.count, pid: field.pid),
                take: UUID(), at: clock.now)
            engine.handle(.valueChanged(field))
            engine.handle(.selectionChanged(field))
            clock.advance(by: 5)
        }
    }

    func type(at offset: Int) {
        clock.advance(by: 0.1)
        clock.press()
        field.base.insert("x", at: offset)
        engine.handle(.valueChanged(field))
        engine.handle(.selectionChanged(field))
    }

    func tick() {
        clock.advance(by: 0.25)
        engine.tick()
    }
}
