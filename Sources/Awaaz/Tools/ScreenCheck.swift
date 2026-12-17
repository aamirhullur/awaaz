import AwaazContext
import AwaazCore
import AwaazStore
import AwaazWriting
import Foundation

// ADR 0013 D99
nonisolated enum ScreenCheck {
    @concurrent
    static func run(
        after seconds: Double, heard: String?, screenFile: URL?, saveTo: URL?, locale: Locale,
        store: HeadlessStore
    ) async -> Int32 {
        try? await Task.sleep(for: .seconds(seconds))
        let text: String
        let started = ContinuousClock.now
        if let screenFile {
            guard let read = try? String(contentsOf: screenFile, encoding: .utf8) else {
                FileHandle.standardError.write(Data("cannot read \(screenFile.path)\n".utf8))
                return 1
            }
            text = read
        } else {
            // ADR 0012 D65
            let found = await Blocking.run { () -> (app: FrontmostApp, text: String)? in
                let reader = SystemAccessibility()
                guard let app = reader.frontmostApp() else { return nil }
                return (app, reader.windowText(pid: app.pid))
            }
            guard let found else {
                FileHandle.standardError.write(Data("no app in front\n".utf8))
                return 1
            }
            print("app: \(found.app.name ?? "?") (\(found.app.bundleID ?? "?"))")
            text = found.text
        }
        if let saveTo { try? text.write(to: saveTo, atomically: true, encoding: .utf8) }
        let screen = ScreenWords(text: text)
        let elapsed = (ContinuousClock.now - started).milliseconds
        print("read \(text.count) characters in \(elapsed) ms")
        print("screen words (\(screen.names.count)): \(screen.names.joined(separator: ", "))")
        guard let heard else { return 0 }
        // ADR 0012 D75
        let read = try? await store.open().store.onQueue { store in
            (try store.vocabulary(), try store.replacementRecords())
        }
        let rules = TextRules(
            vocabulary: read?.0 ?? Vocabulary(), reach: TextRules.reach(read?.1 ?? []))
        let before =
            rules.dictionary(for: locale, expandsSnippets: true)?.correct(heard) ?? heard
        let after =
            rules.dictionary(for: locale, screen: screen, expandsSnippets: true)?.correct(heard)
            ?? heard
        print("heard:  \(heard)")
        print("before: \(before)")
        print("after:  \(after)")
        return 0
    }
}
