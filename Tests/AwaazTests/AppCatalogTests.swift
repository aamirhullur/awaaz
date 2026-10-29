import Testing

@testable import Awaaz

@Suite struct AppCatalogTests {
    private static func app(_ bundleID: String, _ name: String) -> AppCatalog.Entry {
        AppCatalog.Entry(bundleID: bundleID, name: name, url: nil)
    }

    private let running = [
        app("com.apple.Terminal", "Terminal"), app("com.tinyspeck.slackmacgap", "Slack"),
    ]
    private let installed = [
        app("com.apple.mail", "Mail"), app("com.apple.Terminal", "Terminal"),
        app("com.apple.Notes", "notes"), app("com.apple.mail", "Mail"),
    ]

    @Test func openAppsComeFirstAndShowOnceByName() {
        let sections = AppCatalog.sections(running: running, installed: installed, query: "")
        #expect(sections.running.map(\.name) == ["Slack", "Terminal"])
        #expect(sections.installed.map(\.name) == ["Mail", "notes"])
        #expect(sections.all.count == 4)
    }

    @Test func theSearchMatchesNameOrBundleIDInEitherPart() {
        let byName = AppCatalog.sections(running: running, installed: installed, query: "TERM")
        #expect(byName.running.map(\.bundleID) == ["com.apple.Terminal"])
        #expect(byName.installed.isEmpty)
        let byID = AppCatalog.sections(running: running, installed: installed, query: "apple.mail")
        #expect(byID.running.isEmpty)
        #expect(byID.installed.map(\.name) == ["Mail"])
    }

    @Test func aSearchWithNoMatchIsEmpty() {
        let sections = AppCatalog.sections(running: running, installed: installed, query: "xyz")
        #expect(sections.isEmpty)
    }
}
