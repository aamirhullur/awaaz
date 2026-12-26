import AppKit
import ApplicationServices
import AwaazCore
import AwaazTestSupport
import CoreGraphics
import CoreMedia
import Foundation
import GRDB
import ImageIO
import ScreenCaptureKit
import Synchronization
import Testing
import UniformTypeIdentifiers
import VideoToolbox

@testable import Awaaz
@testable import AwaazStore

extension E2E {
    @Suite @MainActor struct SearchLive {
        static let count = 20_000
        static let longWord = String(repeating: "zorblax", count: 40)
        static let arabic = "\u{645}\u{631}\u{62D}\u{628}\u{627}"

        static func history(now: Date) -> [TakeRecord] {
            let filler = [
                "plan", "the", "garden", "and", "boxes", "before", "we", "carry", "them", "over",
                "again", "with", "some", "tea", "in", "morning", "light", "so", "nobody", "waits",
            ]
            let start = Calendar.current.startOfDay(for: now).addingTimeInterval(-5 * 86_400)
            return (0..<count).map { index in
                var words = (0..<14).map {
                    filler[(index * 7 + $0 * (index % 9 + 1)) % filler.count]
                }
                if index % 40 == 3 { words.insert("tangerine", at: 4) }
                if index % 400 == 350 { words.insert("marmalade", at: 6) }
                if index % 1000 == 700 { words.insert("caf\u{E9}", at: 3) }
                if index % 2000 == 900 { words.insert(arabic, at: 5) }
                if index == 15_000 { words.insert("xylophone", at: 5) }
                if index == 9_000 { words.insert(longWord, at: 2) }
                let text = words.joined(separator: " ") + String(format: ", number %05d.", index)
                let app = index % 3 == 0 ? E2EFixture.mail : E2EFixture.notes
                return TakeRecord(
                    startedAt: start.addingTimeInterval(-Double(index) * 1500), durationMs: 6000,
                    rawText: text, finalText: text, mode: .dictate, appBundleID: app.bundleID,
                    appName: app.name,
                    receipt: Receipt(
                        appName: app.name, bundleID: app.bundleID, text: text, insertedAt: start),
                    levels: (0..<72).map { UInt8(($0 * 37 + index) % 200) })
            }
        }

        static func seed(_ takes: [TakeRecord], in root: URL) throws {
            let store = try TakeStore(
                directory: E2EMode.storeDirectory(in: root),
                custody: try E2EMode.custody(in: root), sweepsAudio: false)
            try store.queue.write { db in
                for take in takes { try TakeRow(take, createdAt: take.startedAt).insert(db) }
            }
            try store.close()
        }

        @Test func aPersonSearchesALongHistory() async throws {
            let root = E2EEnvironment.artifacts.appending(
                path: "roots/search-live", directoryHint: .isDirectory)
            let first = try await AppSession.launch("search-seed", root: root)
            let now = first.now
            await first.terminate()
            let made = Self.history(now: now)
            try Self.seed(made, in: root)
            let app = try await AppSession.launch(
                "search-live", root: root,
                arguments: { _ in
                    [E2EMode.heardFlag, "fresh marmalade toast", E2EMode.holdToTalkFlag]
                })
            let drive = try await Drive(app, takes: first.fixture.takes + made)
            do {
                try await Self.play(drive)
            } catch {
                drive.note("stopped", "\(error)")
                app.dumpTree("failure")
                Issue.record(error)
            }
            await drive.end()
            await app.terminate()
            await app.keepEvidence()
        }

        static func play(_ d: Drive) async throws {
            try await d.app.show(.takes)
            try await d.bringToFront()
            let field = try await d.app.element(.id("takes.search"))
            d.watch(field)

            try await d.scene("01-normal-no-recent-match") {
                try await d.type("marmalade", every: .milliseconds(140))
                try await d.settled("marmalade")
            }
            try await d.scene("02-clear") {
                try await d.clear()
                try await d.settled("")
            }
            try await d.scene("03-fast-many-matches") {
                try await d.type("tangerine", every: .milliseconds(45))
                try await d.settled("tangerine")
            }
            try await d.scene("04-scroll-for-older") {
                try await d.scrollToTheEnd("tangerine")
            }
            try await d.scene("05-delete-letters-type-another") {
                for _ in 0..<9 {
                    d.press(Keyboard.delete)
                    try await Task.sleep(for: .milliseconds(35))
                }
                try await d.type("marmalade", every: .milliseconds(45))
                try await d.settled("marmalade")
            }
            try await d.scene("06-select-and-open") {
                let id = try d.expected("marmalade")[2]
                try await d.select(id)
                try await Task.sleep(for: .milliseconds(700))
                try await d.settled("marmalade")
            }
            try await d.scene("07-delete-a-match") {
                let id = try d.expected("marmalade")[2]
                try await d.app.press(.id("takes.delete"))
                d.takes.removeAll { $0.id == id }
                try await d.settled("marmalade")
            }
            try await d.scene("08-undo-the-delete") {
                try d.app.mainWindowNow?.first(.id("takes.list"))?.setFocused()
                try await Task.sleep(for: .milliseconds(300))
                d.note("undo", "with \(d.field?.value ?? "") in the field")
                try await d.app.pressMenuItem(["Edit", "Undo"], identifier: "undo:")
                try await Task.sleep(for: .milliseconds(500))
                d.note("undone", "\(d.field?.value ?? "") in the field, \(d.subtitle ?? "")")
                if d.field?.value != "marmalade" {
                    try await d.app.pressMenuItem(["Edit", "Undo"], identifier: "undo:")
                    try await Task.sleep(for: .milliseconds(500))
                    d.note("undone twice", "\(d.field?.value ?? "") in the field")
                    try await d.clear()
                    try await d.type("marmalade", every: .milliseconds(110))
                }
                d.takes = d.history
                try await d.settled("marmalade")
            }
            try await d.scene("09-a-new-take-while-searching") {
                try await d.dictate(Self.fresh())
                try await d.settled("marmalade")
                try await Task.sleep(for: .seconds(2))
            }
            try await d.scene("10-new-take-while-scrolled") {
                try await d.clear()
                try await d.type("tangerine", every: .milliseconds(45))
                try await d.settled("tangerine")
                try await d.scroll(lines: -30)
                try await Task.sleep(for: .milliseconds(500))
                d.noteRows("before the new take")
                try await d.dictate(Self.fresh())
                try await Task.sleep(for: .seconds(1))
                d.noteRows("after the new take")
                try await d.settled("tangerine")
            }
            try await d.scene("11-filter-while-the-answer-comes") {
                for wait in [0, 150, 300, 400, 500, 600] {
                    try await d.clear()
                    try await d.choose(chip: "Mail", thenTyping: "marmalade", after: wait)
                    try await d.settled("marmalade", app: "Mail")
                    try await d.choose(chip: "All apps")
                    try await d.settled("marmalade")
                }
            }
            for (name, text) in [
                ("12-no-match", "quzzt"), ("13-one-match", "xylophone"),
                ("14-accent", "caf\u{E9}"), ("15-right-to-left", Self.arabic),
            ] {
                try await d.scene(name) {
                    try await d.clear()
                    try await d.type(text, every: .milliseconds(110))
                    try await d.settled(text)
                }
            }
            try await d.scene("16-very-long-word") {
                try await d.clear()
                try await d.type(Self.longWord, every: .milliseconds(12))
                try await d.settled(Self.longWord)
            }
            try await d.scene("17-failed-read") {
                try await d.clear()
                let lock = try Lock(root: d.app.root)
                try await d.type("marmalade", every: .milliseconds(110))
                try await Task.sleep(for: .seconds(1))
                d.note("failed read", d.subtitle ?? "?")
                d.note(
                    "error shown",
                    d.app.mainWindowNow?.first(.containing("could not be read"))?.snapshot.text
                        ?? "none")
                try lock.release()
                d.press(Keyboard.delete)
                try await Task.sleep(for: .milliseconds(300))
                try await d.type("e", every: .milliseconds(50))
                try await d.settled("marmalade")
                d.note(
                    "error after it works again",
                    d.app.mainWindowNow?.first(.containing("could not be read"))?.snapshot.text
                        ?? "none")
            }
            try await d.scene("18-close-while-the-answer-comes") {
                try await d.clear()
                try await d.type("quzzt", every: .milliseconds(45))
                let window = try await d.app.mainWindow()
                if let value = window.attribute("AXCloseButton") {
                    try AXElement(raw: value as! AXUIElement).press()
                }
                try await Wait.until("the window closed") { d.app.mainWindowNow == nil }
                try await Task.sleep(for: .seconds(1))
                #expect(d.app.isRunning)
                try await d.app.reopen()
                _ = try await d.app.mainWindow()
                try await d.app.show(.takes)
                let field = try await d.app.element(.id("takes.search"))
                d.watch(field)
                d.note("search after reopening", field.value ?? "")
                try await d.settled(field.value ?? "")
            }
        }

        static func fresh() -> TakeRecord {
            TakeRecord(
                startedAt: .now, durationMs: 500, rawText: "fresh marmalade toast",
                finalText: "fresh marmalade toast", mode: .dictate, appName: "?")
        }

        final class Lock {
            private let store: TakeStore

            init(root: URL) throws {
                store = try TakeStore(
                    directory: E2EMode.storeDirectory(in: root),
                    custody: try E2EMode.custody(in: root), sweepsAudio: false)
                try store.queue.read { db in
                    try db.execute(sql: "PRAGMA locking_mode = EXCLUSIVE")
                }
                try store.queue.write { db in
                    try db.execute(sql: "CREATE TABLE held (x)")
                    try db.execute(sql: "DROP TABLE held")
                }
            }

            func release() throws { try store.close() }
        }
    }

    @MainActor final class Drive {
        let app: AppSession
        let history: [TakeRecord]
        var takes: [TakeRecord]
        private let film: Film
        private let log: Log
        private var pages = 1
        private var typesWithKeys = true
        private var watcher: Watcher?

        init(_ app: AppSession, takes: [TakeRecord]) async throws {
            self.app = app
            let sorted = takes.sorted { $0.startedAt > $1.startedAt }
            self.takes = sorted
            history = sorted
            log = try Log(app.artifacts.appending(path: "drive.jsonl"))
            film = try await Film(
                window: try await app.mainWindow(), folder: app.artifacts.appending(path: "film"),
                log: log)
        }

        func note(_ kind: String, _ text: String) { log.write(kind, text) }

        func bringToFront() async throws {
            note("pointer", "\(Pointer.check().map { "\($0)" } ?? "may post")")
            try app.app.set("AXFrontmost", kCFBooleanTrue)
            try await Task.sleep(for: .milliseconds(500))
            note("front", "front pid is the app: \(SystemFocus.frontPID == app.pid)")
        }

        func watch(_ field: AXElement) {
            watcher?.stop()
            let subtitle = app.mainWindowNow?.first(.id("page.subtitle"))
            watcher = Watcher(field: field, subtitle: subtitle, log: log)
        }

        var field: AXElement? { watcher?.field }
        var subtitle: String? {
            watcher?.subtitle?.snapshot.text
                ?? app.mainWindowNow?.first(.id("page.subtitle"))?.snapshot.text
        }

        func scene(_ name: String, _ body: () async throws -> Void) async throws {
            film.scene(name)
            note("scene", name)
            do { try await body() } catch {
                note("FAILED", "\(name): \(error)")
                Issue.record("\(name): \(error)")
            }
            try await app.screenshot(
                "search-\(name)", window: try await app.mainWindow(), comparesWithReference: false)
        }

        func press(_ key: CGKeyCode) { Keyboard.press(key, to: app.pid) }

        func type(_ text: String, every gap: Duration) async throws {
            guard let field else { return }
            pages = 1
            try field.setFocused()
            var end = (field.value ?? "")
            let clock = ContinuousClock()
            var next = clock.now
            for character in text {
                end.append(character)
                note("key", String(character))
                if typesWithKeys {
                    post(character)
                    if end.count == 1 || end.unicodeScalars.last?.isASCII == false {
                        let before = clock.now
                        while field.value != end, clock.now - before < .milliseconds(400) {
                            try await Task.sleep(for: .milliseconds(5))
                        }
                        if field.value != end, end.count == 1 {
                            typesWithKeys = false
                            note("keys", "posted keys were dropped, typing through the field")
                            insert(String(character), in: field)
                        }
                    }
                } else {
                    insert(String(character), in: field)
                }
                next += gap
                try await Task.sleep(until: next, clock: clock)
            }
            try await Wait.until("the field to hold what was typed", timeout: .seconds(10)) {
                field.value == end
            }
            note("typed", end.count > 40 ? "\(end.count) letters" : end)
        }

        private func insert(_ text: String, in field: AXElement) {
            try? field.set("AXSelectedText", text as NSString)
        }

        private func post(_ character: Character) {
            let units = Array(String(character).utf16)
            for down in [true, false] {
                guard let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
                else { continue }
                event.keyboardSetUnicodeString(
                    stringLength: units.count, unicodeString: units)
                event.setIntegerValueField(.eventSourceUserData, value: Presence.marker)
                Pointer.posts { event.postToPid(app.pid) }
            }
        }

        func clear() async throws {
            guard let field else { return }
            try field.setFocused()
            pages = 1
            note("key", "escape")
            press(Keyboard.escape)
            do {
                try await Wait.until("the field to clear", timeout: .milliseconds(700)) {
                    (field.value ?? "").isEmpty
                }
            } catch {
                note("clear", "escape did nothing, clearing the field")
                try app.enter("", into: field)
            }
            try await Task.sleep(for: .milliseconds(300))
        }

        static func holds(_ take: TakeRecord, _ query: String) -> Bool {
            [take.finalText, take.appName ?? ""].contains {
                $0.range(of: query, options: query.allSatisfy(\.isASCII) ? .caseInsensitive : [])
                    != nil
            }
        }

        func expected(_ query: String, app filter: String? = nil) throws -> [UUID] {
            let query = query.trimmingCharacters(in: .whitespaces)
            let listed = takes.prefix(200)
            let older = takes.dropFirst(200).filter { Self.holds($0, query) }
            let all =
                query.isEmpty
                ? Array(listed)
                : listed.filter { Self.holds($0, query) } + older.prefix(200 * pages)
            return all.filter { filter == nil || $0.appName == filter }.map(\.id)
        }

        func settled(_ query: String, app filter: String? = nil) async throws {
            let ids = try expected(query, app: filter)
            let start = ProcessInfo.processInfo.systemUptime
            if !query.isEmpty {
                let line = ids.count == 1 ? "1 result" : "\(ids.count) results"
                try await Wait.until(
                    "\(line), found \(subtitle ?? "nothing")", timeout: .seconds(5)
                ) { self.subtitle == line }
            }
            try await Task.sleep(for: .milliseconds(400))
            let took = ProcessInfo.processInfo.systemUptime - start
            let shown = rows().map(\.text)
            let texts = takes.reduce(into: [UUID: String]()) { $0[$1.id] = $1.finalText }
            let wanted = ids.map { texts[$0] ?? "?" }
            let at = wanted.firstIndex { want in
                shown.first.map { $0.localizedCaseInsensitiveContains(want) } ?? false
            }
            let same =
                shown.isEmpty
                ? wanted.isEmpty
                : at.map { at in
                    shown.enumerated().allSatisfy { index, text in
                        at + index < wanted.count
                            && (text.contains("Take text")
                                || text.localizedCaseInsensitiveContains(wanted[at + index]))
                    }
                } ?? false
            note(
                same ? "list right" : "LIST WRONG",
                "\(query.prefix(30)) \(filter ?? ""): \(ids.count) expected, \(shown.count) rows on screen from place \(at ?? -1), subtitle \(subtitle ?? "none"), settled within \(Int(took * 1000)) ms"
            )
            if !same {
                note("rows", shown.joined(separator: " | "))
                Issue.record("the list for \(query.prefix(30)) is not a plain search's")
            }
        }

        func rows() -> [(text: String, y: CGFloat)] {
            guard let list = app.mainWindowNow?.first(.id("takes.list")) else { return [] }
            let frame = list.ancestor(role: "AXScrollArea")?.frame ?? list.frame ?? .infinite
            let shown = (list.attribute("AXVisibleRows") as? [AXUIElement])?.map(AXElement.init)
            return (shown ?? list.children.filter { $0.role == "AXRow" }).compactMap { row in
                guard let box = row.frame, box.intersects(frame), box.height > 40 else {
                    return nil
                }
                let texts = row.descendants().compactMap { $0.snapshot.text }
                let text = texts.joined(separator: " ")
                return text.isEmpty ? nil : (text, box.minY)
            }.sorted { $0.y < $1.y }
        }

        func noteRows(_ moment: String) {
            note(
                "rows \(moment)",
                rows().map { row in "\(Int(row.y)): \(row.text.suffix(70))" }
                    .joined(separator: " | "))
        }

        func select(_ id: UUID) async throws {
            let text = try #require(takes.first { $0.id == id }).finalText
            let list = try await app.element(.id("takes.list"))
            let row = try #require(
                list.children.first { row in
                    row.role == "AXRow" && row.first(.containing(text)) != nil
                })
            if let frame = row.frame {
                note("click", "\(frame)")
                try Pointer.click(at: CGPoint(x: frame.midX, y: frame.minY + 24))
            }
            do {
                try await Wait.until("the detail", timeout: .seconds(2)) {
                    self.app.mainWindowNow?.first(.id("takes.detail"))?.first(.containing(text))
                        != nil
                }
            } catch {
                note("click", "did not open the take, selecting it")
                try row.setSelected()
                try await Wait.until("the detail", timeout: .seconds(4)) {
                    self.app.mainWindowNow?.first(.id("takes.detail"))?.first(.containing(text))
                        != nil
                }
            }
        }

        func scroll(lines: Int32) async throws {
            let list = try await app.element(.id("takes.list"))
            let area = list.ancestor(role: "AXScrollArea")?.frame ?? list.frame
            if let area { try Pointer.move(to: CGPoint(x: area.midX, y: area.midY)) }
            for _ in 0..<abs(lines) {
                guard
                    let event = CGEvent(
                        scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                        wheel1: lines < 0 ? -60 : 60, wheel2: 0, wheel3: 0)
                else { continue }
                event.setIntegerValueField(.eventSourceUserData, value: Presence.marker)
                Pointer.posts { event.post(tap: .cghidEventTap) }
                try await Task.sleep(for: .milliseconds(16))
            }
        }

        func scrollToTheEnd(_ query: String) async throws {
            let whole = takes.filter { Self.holds($0, query) }.count
            for round in 0..<60 {
                let before = subtitle
                try await scroll(lines: -80)
                let now = subtitle
                if now != before { note("more", "\(before ?? "") then \(now ?? "")") }
                if now == "\(whole) results" { break }
                if round == 59 { throw E2EError("only \(now ?? "none") of \(whole)") }
            }
            pages = 3
            note("loaded", subtitle ?? "none")
            try await scroll(lines: -120)
            try await settled(query)
        }

        private func waitForListening() async throws {
            try await Wait.until("the pill") { self.app.pillWindow != nil }
            try await Task.sleep(for: .milliseconds(900))
        }

        func dictate(_ take: TakeRecord) async throws {
            let stored = app.storedTakes ?? 0
            note("dictate", "a tap starts it")
            app.keys(.tap)
            try await waitForListening()
            app.keys(.tap)
            try await Wait.until("the take stored", timeout: .seconds(10)) {
                (self.app.storedTakes ?? 0) > stored
            }
            note("dictate", "\((app.storedTakes ?? 0) - stored) stored")
            takes.insert(take, at: 0)
        }

        func choose(
            chip title: String, thenTyping text: String? = nil, after wait: Int = 0
        ) async throws {
            let button = try await app.element(.id("takes.filter"))
            note("chip", "opening the menu")
            Task.detached { try? button.press() }
            let item = try await Wait.value("the menu item \(title)") {
                self.app.app.descendants(maxDepth: 12).first {
                    $0.role == "AXMenuItem" && ($0.title?.hasPrefix(title) ?? false)
                        && ($0.identifier?.hasPrefix("takes.chip.") ?? false)
                }
            }
            note("chip", "choosing \(title)")
            try item.press()
            if let text, let field {
                try await Task.sleep(for: .milliseconds(wait))
                note("key", "\(text) at once, \(wait) ms after the chip")
                insert(text, in: field)
            }
        }

        func end() async {
            watcher?.stop()
            await film.stop()
            log.close()
        }
    }

    nonisolated final class Log: Sendable {
        private let file: FileHandle
        private let lock = Mutex(())

        init(_ url: URL) throws {
            FileManager.default.createFile(atPath: url.path(percentEncoded: false), contents: nil)
            file = try FileHandle(forWritingTo: url)
        }

        func write(_ kind: String, _ text: String, at: TimeInterval? = nil) {
            let time = at ?? ProcessInfo.processInfo.systemUptime
            let line: [String: Any] = ["ms": Int(time * 1000), "kind": kind, "text": text]
            guard let data = try? JSONSerialization.data(withJSONObject: line, options: .sortedKeys)
            else { return }
            lock.withLock { _ in try? file.write(contentsOf: data + Data("\n".utf8)) }
        }

        func close() { try? file.close() }
    }

    nonisolated final class Watcher: Sendable {
        let field: AXElement
        let subtitle: AXElement?
        private let stopped = Mutex(false)

        init(field: AXElement, subtitle: AXElement?, log: Log) {
            self.field = field
            self.subtitle = subtitle
            let thread = Thread { [self] in
                var last = ""
                while !stopped.withLock({ $0 }) {
                    let start = ProcessInfo.processInfo.systemUptime
                    let typed = field.value ?? ""
                    let shown = subtitle?.snapshot.text ?? "?"
                    let took = ProcessInfo.processInfo.systemUptime - start
                    if took > 0.016 {
                        log.write("main busy", "\(Int(took * 1000)) ms", at: start)
                    }
                    let seen = "\(typed.prefix(40)) => \(shown)"
                    if seen != last { log.write("seen", seen) }
                    last = seen
                    usleep(4000)
                }
            }
            thread.qualityOfService = .userInitiated
            thread.start()
        }

        func stop() { stopped.withLock { $0 = true } }
    }

    nonisolated final class Film: NSObject, SCStreamOutput, @unchecked Sendable {
        private let queue = DispatchQueue(label: "film", qos: .userInitiated)
        private let folder: URL
        private let name = Mutex("00-start")
        private var stream: SCStream?

        @MainActor init(window: AXElement, folder: URL, log: Log) async throws {
            self.folder = folder
            super.init()
            let content = try await SCShareableContent.excludingDesktopWindows(
                false, onScreenWindowsOnly: true)
            let frame = try #require(window.frame)
            let display = try #require(
                content.displays.first { $0.frame.intersects(frame) } ?? content.displays.first)
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let configuration = SCStreamConfiguration()
            configuration.sourceRect = frame.offsetBy(
                dx: -display.frame.minX, dy: -display.frame.minY)
            configuration.width = Int(frame.width)
            configuration.height = Int(frame.height)
            configuration.minimumFrameInterval = CMTime(value: 1, timescale: 60)
            configuration.queueDepth = 8
            configuration.showsCursor = true
            let stream = SCStream(filter: filter, configuration: configuration, delegate: nil)
            try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
            try await stream.startCapture()
            self.stream = stream
            log.write("film", "\(Int(frame.width)) by \(Int(frame.height)) at 60 a second")
        }

        func scene(_ scene: String) { name.withLock { $0 = scene } }

        func stop() async { try? await stream?.stopCapture() }

        func stream(
            _ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer,
            of type: SCStreamOutputType
        ) {
            guard
                let notes = CMSampleBufferGetSampleAttachmentsArray(
                    sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
                let status = notes.first?[.status] as? Int,
                SCFrameStatus(rawValue: status) == .complete, let pixels = sample.imageBuffer
            else { return }
            var made: CGImage?
            VTCreateCGImageFromCVPixelBuffer(pixels, options: nil, imageOut: &made)
            guard let image = made else { return }
            let scene = folder.appending(path: name.withLock { $0 })
            try? FileManager.default.createDirectory(at: scene, withIntermediateDirectories: true)
            let ms = Int(sample.presentationTimeStamp.seconds * 1000)
            let url = scene.appending(path: "\(ms).jpg")
            guard
                let file = CGImageDestinationCreateWithURL(
                    url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
            else { return }
            CGImageDestinationAddImage(
                file, image,
                [kCGImageDestinationLossyCompressionQuality: 0.6] as CFDictionary)
            CGImageDestinationFinalize(file)
        }
    }
}
