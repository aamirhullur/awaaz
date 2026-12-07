import Foundation
import Testing

@testable import AwaazCore

@Suite struct BrowsersTests {
    private let root = URL(filePath: NSTemporaryDirectory())
        .appending(path: "awaaz-browsers-\(UUID().uuidString)", directoryHint: .isDirectory)

    private func app(_ name: String, framework: String, loader: Bool) throws -> URL {
        let app = root.appending(path: "\(name).app", directoryHint: .isDirectory)
        let helpers = app.appending(
            path: "Contents/Frameworks/\(framework).framework/Versions/140.0.1/Helpers",
            directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: helpers, withIntermediateDirectories: true)
        if loader {
            let file = helpers.appending(path: "app_mode_loader")
            #expect(
                FileManager.default.createFile(
                    atPath: file.path(percentEncoded: false), contents: Data()))
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o755], ofItemAtPath: file.path(percentEncoded: false))
        }
        return app
    }

    // ADR 0005 D13
    @Test(arguments: [
        "com.google.Chrome", "com.google.Chrome.helper.renderer", "com.google.Chrome.app.meetapp",
        "com.apple.Safari", "company.thebrowser.dia", "org.chromium.Chromium",
        "org.mozilla.firefox",
    ])
    func aListedBrowserAndItsHelpersAreBrowsers(bundleID: String) {
        #expect(Browsers.contains(bundleID))
        #expect(Browsers.contains(bundleID, at: nil))
    }

    // ADR 0005 D13
    @Test func aChromiumBrowserOffTheListIsABrowserAndSoAreItsHelpers() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let ember = try app("Ember", framework: "Chromium Framework", loader: true)
        #expect(!Browsers.contains("com.example.ember"))
        #expect(Browsers.contains("com.example.ember", at: ember))
        let helper = ember.appending(
            path:
                "Contents/Frameworks/Chromium Framework.framework/Versions/140.0.1/Helpers/Chromium Helper (Renderer).app"
        )
        #expect(Browsers.contains("com.example.ember.helper.renderer", at: helper))
    }

    // ADR 0005 D13
    @Test func aBundleIsProbedOnceUntilItChanges() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let ember = try app("Ember", framework: "Chromium Framework", loader: true)
        #expect(Browsers.contains("com.example.ember", at: ember))
        let loader = ember.appending(
            path:
                "Contents/Frameworks/Chromium Framework.framework/Versions/140.0.1/Helpers/app_mode_loader"
        )
        try FileManager.default.removeItem(at: loader)
        #expect(Browsers.contains("com.example.ember", at: ember), "read from the cache")
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: 60)],
            ofItemAtPath: ember.path(percentEncoded: false))
        #expect(!Browsers.contains("com.example.ember", at: ember), "probed again once it changed")
    }

    // ADR 0005 D13
    @Test func anElectronAppIsNotABrowser() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let chatter = try app("Chatterbox", framework: "Electron Framework", loader: false)
        #expect(!Browsers.contains("com.example.chatterbox", at: chatter))
        #expect(!Browsers.contains("us.zoom.xos", at: root.appending(path: "Missing.app")))
    }
}
