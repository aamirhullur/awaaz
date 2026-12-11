import AppKit
import Foundation
import ImageIO
import Testing

@testable import Awaaz

// ADR 0013 D132
@MainActor
final class AppSession {
    enum Appearance: String, Sendable {
        case light
        case dark
    }

    let name: String
    let root: URL
    let artifacts: URL
    let now: Date
    let fixture: E2EFixture
    let appearance: Appearance
    let arguments: [String]
    private(set) var pid: pid_t = 0

    var app: AXElement { .application(pid) }
    var running: NSRunningApplication? { NSRunningApplication(processIdentifier: pid) }
    // ADR 0013 D133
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

    // ADR 0013 D134
    static func launch(
        _ name: String, appearance: Appearance = .light, opensWindow: Bool = true,
        root chosen: URL? = nil, arguments: (URL) -> [String] = { _ in [] }
    ) async throws -> AppSession {
        let slug = name.replacing("()", with: "").replacing(" ", with: "-")
        let artifacts = E2EEnvironment.artifacts.appending(
            path: "tests/\(slug)-\(appearance.rawValue)", directoryHint: .isDirectory)
        let root =
            chosen
            ?? E2EEnvironment.artifacts.appending(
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

    // ADR 0013 D135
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

    // ADR 0013 D136
    private func start(opensWindow: Bool) async throws {
        let bundle = E2EEnvironment.appBundle
        guard FileManager.default.fileExists(atPath: bundle.path(percentEncoded: false)) else {
            throw E2EError("no app at \(bundle.path(percentEncoded: false)), run script/e2e.sh")
        }
        if opensWindow, let app = SystemFocus.fullScreenApp {
            try Skip.becauseFullScreen(app)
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
        // ADR 0013 D351
        Pointer.drives(pid)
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

    // ADR 0013 D137
    func expectInBackground(
        _ moment: String, sourceLocation: SourceLocation = #_sourceLocation
    ) {
        guard isRunning, SystemFocus.frontPID == pid else { return }
        Issue.record(
            "the E2E app took the focus \(moment); in an E2E run it must stay in the background (E2EMode.staysInBackground)",
            sourceLocation: sourceLocation)
    }

    // ADR 0013 D138
    func reopen() async throws {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        configuration.createsNewApplicationInstance = false
        _ = try await NSWorkspace.shared.openApplication(
            at: E2EEnvironment.appBundle, configuration: configuration)
    }

    func waitForFixture() async throws {
        _ = try await element(
            AXQuery.id("today.headline").with(text: .prefix("Today you said")),
            timeout: .seconds(20))
    }

    // ADR 0013 D139
    func waitForStore() async throws {
        try await Wait.until("the app to write its stored takes", timeout: .seconds(20)) {
            self.storedTakes != nil
        }
    }

    var storedTakes: Int? {
        guard
            let text = try? String(
                contentsOf: E2EMode.storedTakesFile(in: root), encoding: .utf8)
        else { return nil }
        return Int(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    // ADR 0013 D140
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

    // ADR 0013 D141
    func relaunch() async throws {
        await terminate()
        try await start(opensWindow: true)
    }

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
            // ADR 0013 D142
            try Skip.becauseFullScreen(SystemFocus.fullScreenApp ?? "the app in front")
        }
    }

    func settingsPage(timeout: Duration = .seconds(5)) async throws -> AXElement {
        let window = try await mainWindow(timeout: timeout)
        _ = try await element(.idPrefix("settings.tab."), in: window, timeout: timeout)
        return window
    }

    func element(
        _ query: AXQuery, in scope: AXElement? = nil, timeout: Duration = .seconds(5)
    ) async throws -> AXElement {
        try await Wait.value("\(query)", timeout: timeout) {
            let root = scope ?? self.mainWindowNow ?? self.app
            return root.first(query)
        }
    }

    func elements(_ query: AXQuery, in scope: AXElement? = nil) -> [AXElement] {
        (scope ?? mainWindowNow ?? app).all(query)
    }

    func waitGone(
        _ query: AXQuery, in scope: AXElement? = nil, timeout: Duration = .seconds(5)
    ) async throws {
        try await Wait.until("\(query) to go", timeout: timeout) {
            (scope ?? self.mainWindowNow ?? self.app).first(query) == nil
        }
    }

    func press(_ query: AXQuery, in scope: AXElement? = nil) async throws {
        try await element(query, in: scope).press()
    }

    func text(_ query: AXQuery, in scope: AXElement? = nil) async throws -> String {
        let element = try await element(query, in: scope)
        return element.snapshot.text ?? ""
    }

    // ADR 0013 D144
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

    // ADR 0013 D145
    func pressMenuItem(_ path: [String], identifier: String? = nil) async throws {
        let item = try await Wait.value("the menu item \(path.joined(separator: " > "))") {
            try self.mainMenuItem(path, identifier: identifier)
        }
        try item.press()
    }

    // ADR 0013 D146
    func waitOrSkip(
        _ what: String, because reason: String, timeout: Duration = .seconds(3),
        _ effect: () throws -> Bool
    ) async throws {
        do {
            try await Wait.until(what, timeout: timeout, effect)
        } catch {
            try Skip.becauseNoEffect(what, within: timeout, reason: reason)
        }
    }

    // ADR 0013 D147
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

    // ADR 0013 D148
    func sheet(_ id: String, timeout: Duration = .seconds(5)) async throws -> AXElement {
        try await element(.id(id), in: app, timeout: timeout)
    }

    // ADR 0013 D149
    func confirmSheet(_ id: String, button: String) async throws {
        let sheet = try await sheet(id)
        let confirm = try await Wait.value("\(button) to turn on") {
            sheet.first(.id(button)).flatMap { $0.isEnabled == true ? $0 : nil }
        }
        try confirm.press()
        try await waitGone(.id(id), in: app)
    }

    // ADR 0013 D150
    func cancelSheet(_ id: String) async throws {
        let sheet = try await sheet(id)
        try await element(.id("\(id).cancel"), in: sheet).press()
        try await waitGone(.id(id), in: app)
    }

    static func marker(of page: Page) -> AXQuery {
        switch page {
        case .today: .id("today.headline")
        case .takes: .id("takes.list")
        case .meetings: .idPrefix("meetings.")
        case .dictionary: .id("dictionary.addWord")
        case .apps: .id("apps.addApp")
        case .privacy: .id("privacy.exportAll")
        case .settings: .idPrefix("settings.tab.")
        }
    }

    func sidebarRow(_ page: Page) async throws -> AXElement {
        let label = try await element(.id("sidebar.\(page.rawValue)"))
        guard let row = label.ancestor(role: "AXRow") else {
            throw E2EError("the sidebar label of \(page) is in no row")
        }
        return row
    }

    func show(_ page: Page) async throws {
        try await sidebarRow(page).setSelected()
        _ = try await element(Self.marker(of: page))
    }

    var statusItem: AXElement? {
        guard let value = app.attribute("AXExtrasMenuBar"),
            CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        return AXElement(raw: value as! AXUIElement).children.first {
            $0.role == "AXMenuBarItem"
        }
    }

    // ADR 0013 D151
    var statusMenuItems: [AXElement] {
        statusItem?.children.first { $0.role == "AXMenu" }?.children ?? []
    }

    func pressStatusMenuItem(_ title: String) async throws {
        let item = try await Wait.value("the menu bar item \(title)") {
            self.statusMenuItems.first { $0.title == title }
        }
        try item.press()
    }

    // ADR 0013 D152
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

    // ADR 0013 D153
    @discardableResult
    func screenshot(
        _ screen: String, window: AXElement, comparesWithReference: Bool = true,
        redacting query: AXQuery? = nil,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async throws -> URL {
        let file = "\(screen)-\(appearance.rawValue)"
        let url = artifacts.appending(path: "\(file).png")
        let collected = E2EEnvironment.artifacts.appending(path: "screens/\(file).png")
        // ADR 0013 D154
        let id = try await Wait.value("the window server's id for \(window)") {
            window.frame.flatMap { Screenshot.windowID(pid: self.pid, frame: $0) }
        }
        let redaction: CGRect?
        if let query {
            let field = try await element(query, in: window)
            guard let frame = window.frame, !frame.isEmpty, let text = field.frame, !text.isEmpty,
                frame.contains(text)
            else { throw E2EError("no window-relative redaction frame for \(query)") }
            redaction = CGRect(
                x: (text.minX - frame.minX) / frame.width,
                y: (text.minY - frame.minY) / frame.height,
                width: text.width / frame.width, height: text.height / frame.height)
        } else {
            redaction = nil
        }
        var previous: PixelImage?
        var small: PixelImage?
        for _ in 0..<6 {
            try await Screenshot.capture(windowID: id, to: url)
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
            else { throw E2EError("unreadable screenshot \(url.lastPathComponent)") }
            let current = PixelImage(image, width: ImageDiff.width, redacting: redaction)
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
        // ADR 0013 D344
        if E2EEnvironment.isGitHubActions {
            try Skip.notCompared(
                file, because: "the GitHub runner draws at 1x, the references at 2x")
            return url
        }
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

    func dumpTree(_ name: String, of element: AXElement? = nil) {
        let tree = (element ?? mainWindowNow ?? app).dump()
        try? tree.write(
            to: artifacts.appending(path: "\(name).ax.txt"), atomically: true, encoding: .utf8)
    }
}

// ADR 0013 D155
@MainActor
func withApp(
    _ name: String = #function, appearance: AppSession.Appearance = .light,
    opensWindow: Bool = true, root: URL? = nil, arguments: (URL) -> [String] = { _ in [] },
    _ body: (AppSession) async throws -> Void
) async throws {
    let session = try await AppSession.launch(
        name, appearance: appearance, opensWindow: opensWindow, root: root, arguments: arguments)
    do {
        try await body(session)
    } catch {
        session.dumpTree("failure")
        session.expectInBackground("during the test")
        await session.terminate()
        await session.keepEvidence()
        throw error
    }
    session.expectInBackground("during the test")
    await session.terminate()
}
