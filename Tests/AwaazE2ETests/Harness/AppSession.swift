import AppKit
import Foundation
import ImageIO
import Testing

@testable import Awaaz

/// One launch of Awaaz E2E.app on a throwaway folder: the store, the takes' audio and the key
/// live in `root`, the settings in the E2E bundle's own defaults domain, which the app wipes
/// for a fresh folder. The session tracks its own process id and only ever ends that process.
@MainActor
final class AppSession {
    /// The appearance the app is pinned to.
    enum Appearance: String, Sendable {
        case light
        case dark
    }

    let name: String
    let root: URL
    /// This test's folder for screenshots and dumps.
    let artifacts: URL
    let now: Date
    let fixture: E2EFixture
    let appearance: Appearance
    /// Launch arguments beyond the folder, the moment and the appearance, such as
    /// `--e2e-export <folder>`; kept for a relaunch.
    let arguments: [String]
    private(set) var pid: pid_t = 0

    var app: AXElement { .application(pid) }
    var running: NSRunningApplication? { NSRunningApplication(processIdentifier: pid) }
    /// Whether the process is alive, asked of the kernel: NSRunningApplication's view of it
    /// trails, and once said a live app had ended, which left it running after its test.
    var isRunning: Bool { pid > 0 && kill(pid, 0) == 0 }
    var activationPolicy: NSApplication.ActivationPolicy? { running?.activationPolicy }

    private init(
        name: String, root: URL, artifacts: URL, now: Date, appearance: Appearance,
        arguments: [String]
    ) {
        self.name = name
        self.root = root
        self.artifacts = artifacts
        self.now = now
        self.appearance = appearance
        self.arguments = arguments
        fixture = E2EFixture(now: now)
    }

    /// Launches a fresh app for the test `name`, seeded with the fixture around now, with its
    /// window open on Today, or with no window when `opensWindow` is false: such a launch needs
    /// no Accessibility view of a window, so it runs with a full-screen app in front, and is
    /// ready once the app has written how many takes it holds. `arguments` go to the app after
    /// the harness's own.
    static func launch(
        _ name: String, appearance: Appearance = .light, opensWindow: Bool = true,
        arguments: (URL) -> [String] = { _ in [] }
    ) async throws -> AppSession {
        let slug = name.replacing("()", with: "").replacing(" ", with: "-")
        let artifacts = E2EEnvironment.artifacts.appending(
            path: "tests/\(slug)-\(appearance.rawValue)", directoryHint: .isDirectory)
        let root = E2EEnvironment.artifacts.appending(
            path: "roots/\(slug)-\(appearance.rawValue)-\(UUID().uuidString.prefix(8))",
            directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: artifacts, withIntermediateDirectories: true)
        let session = AppSession(
            name: slug, root: root, artifacts: artifacts, now: .now, appearance: appearance,
            arguments: arguments(root))
        try await session.start(opensWindow: opensWindow)
        if opensWindow {
            try await session.waitForFixture()
        } else {
            try await session.waitForStore()
        }
        return session
    }

    /// Ends any E2E app a crashed run left behind: only the E2E bundle, never Awaaz or Dev.
    static func endStrays() async {
        for app in NSRunningApplication.runningApplications(
            withBundleIdentifier: E2EEnvironment.bundleID)
        {
            kill(app.processIdentifier, SIGKILL)
        }
        try? await Wait.until("stray E2E apps to end", timeout: .seconds(5)) {
            NSRunningApplication.runningApplications(
                withBundleIdentifier: E2EEnvironment.bundleID
            ).isEmpty
        }
    }

    /// Launches the bundle through Launch Services without activating it: its windows open
    /// behind the app in front and never take the focus. Nothing in the harness activates it
    /// later, raises its windows or brings another app forward.
    private func start(opensWindow: Bool) async throws {
        let bundle = E2EEnvironment.appBundle
        guard FileManager.default.fileExists(atPath: bundle.path(percentEncoded: false)) else {
            throw E2EError("no app at \(bundle.path(percentEncoded: false)), run script/e2e.sh")
        }
        if opensWindow, let app = SystemFocus.fullScreenApp {
            try Test.cancel(Self.fullScreenSkip(app))
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.activates = false
        configuration.addsToRecentItems = false
        var arguments = [
            E2EMode.flag, root.path(percentEncoded: false),
            E2EMode.nowFlag, String(now.timeIntervalSince1970),
            E2EMode.appearanceFlag, appearance.rawValue,
            "-ApplePersistenceIgnoreState", "YES",
        ]
        if opensWindow {
            arguments += ["--open", "takes"]
        }
        configuration.arguments = arguments + self.arguments
        let launched = try await NSWorkspace.shared.openApplication(
            at: bundle, configuration: configuration)
        pid = launched.processIdentifier
        try await Wait.until("the app to finish launching", timeout: .seconds(20)) {
            launched.isFinishedLaunching
        }
        try await Wait.until("the menu bar item", timeout: .seconds(20)) {
            self.statusItem != nil
        }
        if opensWindow {
            _ = try await mainWindow(timeout: .seconds(20))
        }
        expectInBackground("after launch")
    }

    /// Records an issue when the app under test has the keyboard focus: the run drives it in
    /// the background, so the person's app must keep the focus throughout.
    func expectInBackground(
        _ moment: String, sourceLocation: SourceLocation = #_sourceLocation
    ) {
        guard isRunning, SystemFocus.frontPID == pid else { return }
        Issue.record(
            "the E2E app took the focus \(moment); in an E2E run it must stay in the background (E2EMode.staysInBackground)",
            sourceLocation: sourceLocation)
    }

    /// Opens the app again as Finder or Spotlight would, without activating it: Launch Services
    /// hands the running instance a reopen event.
    func reopen() async throws {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        configuration.createsNewApplicationInstance = false
        _ = try await NSWorkspace.shared.openApplication(
            at: E2EEnvironment.appBundle, configuration: configuration)
    }

    /// Waits until the fixture is on screen: the headline counts the seeded words.
    func waitForFixture() async throws {
        _ = try await element(
            AXQuery.id("today.headline").with(text: .prefix("Today you said")),
            timeout: .seconds(20))
    }

    /// Waits until the store is open and seeded and the hotkey listens: the app has written how
    /// many takes it holds.
    func waitForStore() async throws {
        try await Wait.until("the app to write its stored takes", timeout: .seconds(20)) {
            self.storedTakes != nil
        }
    }

    /// How many takes the app's store holds, as the app last wrote it; nil before it is ready.
    var storedTakes: Int? {
        guard
            let text = try? String(
                contentsOf: E2EMode.storedTakesFile(in: root), encoding: .utf8)
        else { return nil }
        return Int(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Ends the app gracefully, the way Quit would not: a SIGTERM, which the app does not
    /// handle, then a SIGKILL if it lingers. Only this session's process is touched.
    func terminate() async {
        guard pid > 0, isRunning else { return }
        kill(pid, SIGTERM)
        if (try? await Wait.until("the app to end", timeout: .seconds(5), { !self.isRunning }))
            == nil
        {
            kill(pid, SIGKILL)
            try? await Wait.until("the app to be killed", timeout: .seconds(5)) {
                !self.isRunning
            }
        }
    }

    /// Ends the app and starts it again on the same folder, which keeps the store and settings.
    func relaunch() async throws {
        await terminate()
        try await start(opensWindow: true)
    }

    // MARK: Windows

    var windows: [AXElement] { app.windows }

    var mainWindowNow: AXElement? {
        windows.first { $0.identifier == WindowID.main }
    }

    func mainWindow(timeout: Duration = .seconds(5)) async throws -> AXElement {
        do {
            return try await Wait.value("the main window", timeout: timeout) {
                self.mainWindowNow
            }
        } catch  where Screenshot.hasWindowOffScreen(pid: pid) {
            // The person went full screen after the launch: the window sits on the desktop
            // Space, where Accessibility cannot see it.
            try Test.cancel(Self.fullScreenSkip(SystemFocus.fullScreenApp ?? "the app in front"))
        }
    }

    /// Why a window journey skips while a full-screen app is in front. It never leaves full
    /// screen for the person and never puts its window on their full-screen Space: macOS shows
    /// another app's window there only above the full-screen app (tried 2026-11-18).
    static func fullScreenSkip(_ app: String) -> Comment {
        Comment(
            rawValue:
                "skipped: \(app) is full screen, so the main window would open on another Space where"
                + " Accessibility cannot see it; run window suites with no full-screen app in front"
        )
    }

    /// The main window once it shows the Settings page.
    func settingsPage(timeout: Duration = .seconds(5)) async throws -> AXElement {
        let window = try await mainWindow(timeout: timeout)
        _ = try await element(.idPrefix("settings.tab."), in: window, timeout: timeout)
        return window
    }

    // MARK: Elements

    /// The first element matching `query` in `scope` (the main window by default), once there.
    func element(
        _ query: AXQuery, in scope: AXElement? = nil, timeout: Duration = .seconds(5)
    ) async throws -> AXElement {
        try await Wait.value("\(query)", timeout: timeout) {
            let root = scope ?? self.mainWindowNow ?? self.app
            return root.first(query)
        }
    }

    /// Every element matching `query` now.
    func elements(_ query: AXQuery, in scope: AXElement? = nil) -> [AXElement] {
        (scope ?? mainWindowNow ?? app).all(query)
    }

    /// Waits until nothing matches `query`.
    func waitGone(
        _ query: AXQuery, in scope: AXElement? = nil, timeout: Duration = .seconds(5)
    ) async throws {
        try await Wait.until("\(query) to go", timeout: timeout) {
            (scope ?? self.mainWindowNow ?? self.app).first(query) == nil
        }
    }

    /// Presses the first element matching `query`.
    func press(_ query: AXQuery, in scope: AXElement? = nil) async throws {
        try await element(query, in: scope).press()
    }

    /// The text of the first element matching `query`, once one is there.
    func text(_ query: AXQuery, in scope: AXElement? = nil) async throws -> String {
        let element = try await element(query, in: scope)
        return element.snapshot.text ?? ""
    }

    /// Writes `text` into `field` through Accessibility, replacing what it holds, without a
    /// key. The field is focused and its whole text selected, then the selection is replaced,
    /// which goes through the field editor, so a SwiftUI binding hears it as it hears typing;
    /// a field that takes no selected-text write gets its AXValue set instead. Focusing a field
    /// makes it the first responder of its window; it does not bring the app in front.
    func enter(_ text: String, into field: AXElement) throws {
        let replaced: Bool = {
            guard (try? field.setFocused()) != nil else { return false }
            var whole = CFRange(location: 0, length: (field.value ?? "").utf16.count)
            guard let range = AXValueCreate(.cfRange, &whole),
                (try? field.set("AXSelectedTextRange", range)) != nil
            else { return false }
            return (try? field.set("AXSelectedText", text as NSString)) != nil
        }()
        if !replaced || field.value != text {
            try field.set(value: text)
        }
    }

    /// Presses the main menu's item at `path` through Accessibility, as its shortcut would,
    /// without bringing the app in front. An item that acts on the key window (Undo, Delete)
    /// may do nothing while the app is in the background, so the caller waits for its effect
    /// with `waitOrSkip`.
    func pressMenuItem(_ path: [String], identifier: String? = nil) async throws {
        let item = try await Wait.value("the menu item \(path.joined(separator: " > "))") {
            try self.mainMenuItem(path, identifier: identifier)
        }
        try item.press()
    }

    /// Waits for `effect`, and when it does not come within `timeout`, cancels the test, which
    /// reports it skipped with `reason`, instead of failing it. For steps a background app may
    /// not answer: keys posted to its process, and menu items that act on its key window.
    func waitOrSkip(
        _ what: String, because reason: String, timeout: Duration = .seconds(3),
        _ effect: () throws -> Bool
    ) async throws {
        do {
            try await Wait.until(what, timeout: timeout, effect)
        } catch {
            try Test.cancel("skipped: no \(what) within \(timeout); \(reason)")
        }
    }

    /// Posts `keys` to the app's process only (`CGEvent.postToPid`, never the HID or session
    /// event tap), after focusing `element` through Accessibility when one is given, and waits
    /// for `effect`. A process that is not the active app may drop keys, so the test skips
    /// rather than fails when the effect does not come; such tests carry `.keysToProcess`.
    func keysToProcess(
        _ keys: [CGKeyCode], flags: CGEventFlags = [], focusing element: AXElement? = nil,
        expecting what: String, timeout: Duration = .seconds(3), _ effect: () throws -> Bool
    ) async throws {
        if let element {
            try? element.setFocused()
        }
        for key in keys {
            Keyboard.press(key, flags: flags, to: pid)
        }
        try await waitOrSkip(
            what,
            because:
                "the keys were posted to the app's process only, and an app in the background may drop them",
            timeout: timeout, effect)
    }

    // MARK: Sheets

    /// The sheet `id` (an AwaazSheet's identifier, such as `dictionary.addWord.sheet`), which
    /// sits in a sheet window of its own, so it is looked for across the app.
    func sheet(_ id: String, timeout: Duration = .seconds(5)) async throws -> AXElement {
        try await element(.id(id), in: app, timeout: timeout)
    }

    /// Return on a sheet: presses its primary button `button` once it is on, and waits for
    /// the sheet `id` to go.
    func confirmSheet(_ id: String, button: String) async throws {
        let sheet = try await sheet(id)
        let confirm = try await Wait.value("\(button) to turn on") {
            sheet.first(.id(button)).flatMap { $0.isEnabled == true ? $0 : nil }
        }
        try confirm.press()
        try await waitGone(.id(id), in: app)
    }

    /// Escape on a sheet, through its Cancel button, `<id>.cancel`; waits for it to go.
    func cancelSheet(_ id: String) async throws {
        let sheet = try await sheet(id)
        try await element(.id("\(id).cancel"), in: sheet).press()
        try await waitGone(.id(id), in: app)
    }

    // MARK: Navigation

    /// The element that shows `page` is in front.
    static func marker(of page: Page) -> AXQuery {
        switch page {
        case .today: .id("today.headline")
        case .takes: .id("takes.list")
        case .dictionary: .id("dictionary.addWord")
        case .apps: .id("apps.addApp")
        case .privacy: .id("privacy.exportAll")
        case .settings: .idPrefix("settings.tab.")
        }
    }

    /// The sidebar row of `page`.
    func sidebarRow(_ page: Page) async throws -> AXElement {
        let label = try await element(.id("sidebar.\(page.rawValue)"))
        guard let row = label.ancestor(role: "AXRow") else {
            throw E2EError("the sidebar label of \(page) is in no row")
        }
        return row
    }

    /// Selects `page` in the sidebar, as a click would, and waits for it.
    func show(_ page: Page) async throws {
        try await sidebarRow(page).setSelected()
        _ = try await element(Self.marker(of: page))
    }

    // MARK: Menus

    /// The menu bar item, nil while Show in menu bar is off.
    var statusItem: AXElement? {
        guard let value = app.attribute("AXExtrasMenuBar"),
            CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        return AXElement(raw: value as! AXUIElement).children.first {
            $0.role == "AXMenuBarItem"
        }
    }

    /// The items of the menu bar item's menu, read without opening it.
    var statusMenuItems: [AXElement] {
        statusItem?.children.first { $0.role == "AXMenu" }?.children ?? []
    }

    /// Presses the menu bar menu's item titled `title`.
    func pressStatusMenuItem(_ title: String) async throws {
        let item = try await Wait.value("the menu bar item \(title)") {
            self.statusMenuItems.first { $0.title == title }
        }
        try item.press()
    }

    /// The main menu's item at `path`, by titles from the menu bar down; the last step also
    /// matches `identifier`, the item's action such as `undo:`, when one is given. Read from the
    /// app's AXMenuBar, which answers whether or not the app is in front.
    func mainMenuItem(_ path: [String], identifier: String? = nil) throws -> AXElement {
        guard let value = app.attribute("AXMenuBar"), CFGetTypeID(value) == AXUIElementGetTypeID()
        else { throw E2EError("the app has no menu bar") }
        var current = AXElement(raw: value as! AXUIElement)
        for (index, step) in path.enumerated() {
            let items = current.children.flatMap { child in
                child.role == "AXMenu" ? child.children : [child]
            }
            let isLast = index == path.count - 1
            guard
                let next = items.first(where: { item in
                    if isLast, let identifier, item.identifier == identifier { return true }
                    return item.title == step || item.title?.hasPrefix(step) == true
                })
            else { throw E2EError("no menu item \(step) in \(path)") }
            current = next
        }
        return current
    }

    // MARK: Screenshots

    /// Captures `window` as `<name>-<appearance>.png` in the test's folder, once two captures
    /// in a row agree, compares it with the reference (or records it under
    /// AWAAZ_E2E_RECORD=1), and returns the full size file.
    @discardableResult
    func screenshot(
        _ screen: String, window: AXElement, comparesWithReference: Bool = true,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async throws -> URL {
        let file = "\(screen)-\(appearance.rawValue)"
        let url = artifacts.appending(path: "\(file).png")
        let collected = E2EEnvironment.artifacts.appending(path: "screens/\(file).png")
        // A window that just changed size settles before its frame and
        // the window server's agree.
        let id = try await Wait.value("the window server's id for \(window)") {
            window.frame.flatMap { Screenshot.windowID(pid: self.pid, frame: $0) }
        }
        var previous: PixelImage?
        var small: PixelImage?
        for _ in 0..<6 {
            try await Screenshot.capture(windowID: id, to: url)
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
            else { throw E2EError("unreadable screenshot \(url.lastPathComponent)") }
            let current = PixelImage(image, width: ImageDiff.width)
            small = current
            if let previous, ImageDiff.compare(previous, current).changedFraction < 0.002 {
                break
            }
            previous = current
            try await Task.sleep(for: .milliseconds(150))
        }
        try FileManager.default.createDirectory(
            at: collected.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: collected)
        try FileManager.default.copyItem(at: url, to: collected)
        guard comparesWithReference, let small else { return url }
        let reference = E2EEnvironment.references.appending(path: "\(file).png")
        if E2EEnvironment.records {
            try FileManager.default.createDirectory(
                at: E2EEnvironment.references, withIntermediateDirectories: true)
            try small.png?.write(to: reference)
            return url
        }
        guard let expected = PixelImage.read(reference) else {
            Issue.record(
                "no reference for \(file); record one with AWAAZ_E2E_RECORD=1",
                sourceLocation: sourceLocation)
            return url
        }
        let result = ImageDiff.compare(expected, small)
        if !result.passes(.screen) {
            try small.png?.write(to: artifacts.appending(path: "\(file).actual.png"))
            try ImageDiff.difference(expected, small)?.png?.write(
                to: artifacts.appending(path: "\(file).diff.png"))
            Issue.record(
                "\(file) differs from its reference: mean \(result.meanDifference), changed \(result.changedFraction), same size \(result.sameSize); see \(artifacts.path(percentEncoded: false))",
                sourceLocation: sourceLocation)
        }
        return url
    }

    /// Writes the window's Accessibility tree next to the screenshots, for a failure.
    func dumpTree(_ name: String, of element: AXElement? = nil) {
        let tree = (element ?? mainWindowNow ?? app).dump()
        try? tree.write(
            to: artifacts.appending(path: "\(name).ax.txt"), atomically: true, encoding: .utf8)
    }
}

/// Runs `body` against a fresh app and ends it whatever happens, dumping the window's tree when
/// the body throws, and records an issue when the app ends the test with the focus. `arguments`
/// gives extra launch arguments from the throwaway folder.
@MainActor
func withApp(
    _ name: String = #function, appearance: AppSession.Appearance = .light,
    opensWindow: Bool = true, arguments: (URL) -> [String] = { _ in [] },
    _ body: (AppSession) async throws -> Void
) async throws {
    let session = try await AppSession.launch(
        name, appearance: appearance, opensWindow: opensWindow, arguments: arguments)
    do {
        try await body(session)
    } catch {
        session.dumpTree("failure")
        session.expectInBackground("during the test")
        await session.terminate()
        throw error
    }
    session.expectInBackground("during the test")
    await session.terminate()
}
