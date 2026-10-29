import AppKit
import AwaazCore
import AwaazStore
import Foundation
import Testing

@testable import Awaaz

/// The automated half of "the UI is fine": every primary control of a page sits inside the
/// window, under the toolbar, clear of the traffic lights and of each other, with the label it
/// should have; and every screen is captured and compared with its reference.
@MainActor
enum VisualChecks {
    /// The controls a page cannot do without, which must be fully visible at any window size.
    static func primaryControls(of page: Page) -> [AXQuery] {
        switch page {
        case .today:
            [.id("today.headline"), .id("page.subtitle"), .id("today.link.takes")]
        case .takes:
            [
                .id("takes.dayTitle"), .id("takes.previousDay"), .id("takes.nextDay"),
                .id("takes.filter"), .id("takes.search"),
            ]
        case .dictionary:
            [
                .id("dictionary.search"), .id("dictionary.addWord"), .id("dictionary.tab.all"),
                .id("dictionary.tab.learned"), .id("dictionary.tab.snippets"),
                .id("dictionary.tab.neverLearn"),
            ]
        case .apps:
            [.id("apps.addApp"), .id("apps.profileList.terminal"), .id("apps.level")]
        case .privacy:
            [
                .role("AXHeading", "Nothing you say leaves this Mac"),
                .role("AXStaticText", "Network"),
            ]
        case .settings:
            E2E.Settings.tabs.map { .id("settings.tab.\($0.lowercased())") }
        }
    }

    /// The labels that must read in full, as the sidebar and headers should say them.
    static let sidebarLabels: [(id: String, text: String)] = [
        ("sidebar.today", "Today"), ("sidebar.takes", "Takes"),
        ("sidebar.dictionary", "Dictionary"), ("sidebar.apps", "Apps"),
        ("sidebar.privacy", "Privacy"), ("sidebar.settings", "Settings"),
    ]

    /// Checks the sidebar and `page`'s primary controls against the window's frame, its
    /// toolbar and its traffic lights, and that no two of them overlap.
    static func layout(
        of page: Page, in app: AppSession, screen: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async throws {
        let window = try await app.mainWindow()
        guard let frame = window.frame else { throw E2EError("the window has no frame") }
        let toolbar = window.first(.role("AXToolbar"))?.frame
        let titlebar = max((toolbar?.maxY ?? frame.minY + 28) - frame.minY, 28)
        let content = Layout.contentRect(window: frame, titlebarHeight: titlebar)
        let lights = window.children.filter {
            ["AXCloseButton", "AXMinimizeButton", "AXZoomButton"].contains($0.subrole ?? "")
        }.compactMap(\.frame)

        var frames: [(name: String, frame: CGRect)] = []
        for (id, text) in sidebarLabels {
            let label = try await app.element(.id(id))
            #expect(
                label.snapshot.text == text, "\(id) reads \(label.snapshot.text ?? "nothing")",
                sourceLocation: sourceLocation)
            frames.append((id, label.frame ?? .zero))
        }
        frames.append(("pill.mini", try await app.element(.id("pill.mini")).frame ?? .zero))
        var controls: [(name: String, frame: CGRect)] = []
        for query in primaryControls(of: page) {
            let element = try await app.element(query)
            controls.append(("\(query)", element.frame ?? .zero))
        }
        frames += controls
        let problems = Layout.misplaced(frames, content: content, chrome: lights)
        #expect(problems.isEmpty, "\(screen): \(problems)", sourceLocation: sourceLocation)
        for (index, a) in controls.enumerated() {
            for b in controls.dropFirst(index + 1) where Layout.overlaps(a.frame, b.frame) {
                Issue.record(
                    "\(screen): \(a.name) overlaps \(b.name)", sourceLocation: sourceLocation)
            }
        }
        let texts = window.all(.role("AXStaticText")).compactMap { element in
            let snapshot = element.snapshot
            return snapshot.text.flatMap { text in snapshot.frame.map { (text, $0) } }
        }
        let squeezed = Layout.squeezed(texts, within: content)
        #expect(
            squeezed.isEmpty, "\(screen): text squeezed into a sliver: \(squeezed)",
            sourceLocation: sourceLocation)
    }

    /// `layout` for a page. Found by these checks and fixed since: the Apps page's Tone row
    /// squeezed a few letters to a line, and its editor running past the window's edge at the
    /// minimum width.
    static func check(
        _ page: Page, in app: AppSession, screen: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async throws {
        try await layout(of: page, in: app, screen: screen, sourceLocation: sourceLocation)
    }
}

extension E2E {
    @Suite @MainActor struct Visual {
        @Test(arguments: [AppSession.Appearance.light, .dark])
        func everyScreenInBothAppearances(appearance: AppSession.Appearance) async throws {
            try await withApp(appearance: appearance) { app in
                for page in Page.allCases {
                    try await app.show(page)
                    try await VisualChecks.check(page, in: app, screen: page.rawValue)
                    try await app.screenshot("page-\(page.rawValue)", window: app.mainWindow())
                }
                try await app.show(.takes)
                try await E2E.Takes.select(app, holding: E2EFixture.missedTodayText)
                try await app.screenshot("takes-missed-detail", window: app.mainWindow())
                try await app.show(.dictionary)
                for tab in ["snippets", "neverLearn"] {
                    try await app.press(.id("dictionary.tab.\(tab)"))
                    _ = try await app.element(
                        AXQuery.id("dictionary.tab.\(tab)").with(role: "AXButton"))
                    try await Wait.until("the \(tab) tab selected") {
                        app.mainWindowNow?.first(.id("dictionary.tab.\(tab)"))?.isSelected == true
                    }
                    try await app.screenshot("dictionary-\(tab)", window: app.mainWindow())
                }
                try await app.show(.settings)
                let settings = try await app.settingsPage()
                for title in E2E.Settings.tabs {
                    try await E2E.Settings.show(title, in: app)
                    _ = try await app.element(
                        .id(E2E.Settings.controls[title] ?? ""), in: settings)
                    // Microphone lists this Mac's inputs, which come and go (AirPods), so its
                    // height is the Mac's, not the app's: captured, never compared.
                    try await app.screenshot(
                        "settings-\(title.lowercased())", window: app.mainWindow(),
                        comparesWithReference: title != "Microphone")
                }
            }
        }
    }

    @Suite @MainActor struct Isolation {
        @Test func theRunOnlyTouchesItsThrowawayFolder() async throws {
            try await withApp { app in
                let store = E2EMode.storeDirectory(in: app.root)
                #expect(
                    FileManager.default.fileExists(
                        atPath: store.appending(path: "awaaz.sqlite").path(percentEncoded: false)))
                #expect(
                    FileManager.default.fileExists(
                        atPath: app.root.appending(path: "e2e.key").path(percentEncoded: false)))
                let files = Self.openFiles(of: app.pid)
                let real = files.filter {
                    $0.contains("/Application Support/Awaaz")
                        || $0.contains("com.razah.awaaz.dev.plist")
                        || $0.hasPrefix("/Applications/Awaaz.app")
                }
                #expect(real.isEmpty, "the E2E app opened real files: \(real)")
                #expect(files.contains { $0.hasPrefix(store.path(percentEncoded: false)) })
                let helpers = NSWorkspace.shared.runningApplications.filter {
                    $0.executableURL?.path(percentEncoded: false).contains(
                        "Awaaz E2E.app/Contents/Helpers") == true
                }
                #expect(helpers.isEmpty, "no crash helper in an E2E run")
                #expect(!Self.childProcesses(of: app.pid).contains { $0.contains("AwaazRelaunch") })
            }
        }

        @Test func theE2EBundleRefusesToRunWithoutAFolder() async throws {
            let home = E2EEnvironment.artifacts.appending(path: "roots/refusal-home")
            try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
            let process = Process()
            process.executableURL = E2EEnvironment.appBundle.appending(
                path: "Contents/MacOS/Awaaz E2E")
            // Belt and braces: were the guard ever broken, the app would still only see a
            // throwaway home.
            process.environment = ["CFFIXED_USER_HOME": home.path(percentEncoded: false)]
            try process.run()
            try await Wait.until("the bundle to refuse", timeout: .seconds(10)) {
                !process.isRunning
            }
            #expect(process.terminationStatus == 64)
            let made = try FileManager.default.contentsOfDirectory(
                atPath: home.path(percentEncoded: false))
            #expect(made.isEmpty, "the refused launch wrote \(made)")
        }

        static func openFiles(of pid: pid_t) -> [String] {
            run("/usr/sbin/lsof", ["-p", "\(pid)", "-Fn"]).split(separator: "\n").compactMap {
                $0.hasPrefix("n") ? String($0.dropFirst()) : nil
            }
        }

        static func childProcesses(of pid: pid_t) -> [String] {
            run("/bin/ps", ["-A", "-o", "ppid=,command="]).split(separator: "\n").compactMap {
                line in
                let parts = line.trimmingCharacters(in: .whitespaces).split(
                    separator: " ", maxSplits: 1)
                guard parts.count == 2, Int32(parts[0]) == pid else { return nil }
                return String(parts[1])
            }
        }

        static func run(_ tool: String, _ arguments: [String]) -> String {
            let process = Process()
            process.executableURL = URL(filePath: tool)
            process.arguments = arguments
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = Pipe()
            try? process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return String(decoding: data, as: UTF8.self)
        }
    }
}
