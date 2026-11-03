import AwaazContext
import AwaazStore
import AwaazWriting
import Foundation

/// `--read-screen <seconds>`: waits, so another app can be brought to the front, then reads the
/// front window as a take does and prints how long the read took, how much text it found and the
/// screen words it keeps. With `--heard "<text>"` it also prints that text through the dictionary
/// without and with the screen words, the before and after of one take. `--screen-text <file>`
/// takes the screen's text from a file instead of a window; `--screen-out <file>` saves the text
/// read, to replay it later.
nonisolated enum ScreenCheck {
    @concurrent
    static func run(
        after seconds: Double, heard: String?, screenFile: URL?, saveTo: URL?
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
            let reader = SystemAccessibility()
            guard let app = reader.frontmostApp() else {
                FileHandle.standardError.write(Data("no app in front\n".utf8))
                return 1
            }
            print("app: \(app.name ?? "?") (\(app.bundleID ?? "?"))")
            text = reader.windowText(pid: app.pid)
        }
        if let saveTo { try? text.write(to: saveTo, atomically: true, encoding: .utf8) }
        let screen = ScreenWords(text: text)
        let elapsed = (ContinuousClock.now - started).milliseconds
        print("read \(text.count) characters in \(elapsed) ms")
        print("screen words (\(screen.names.count)): \(screen.names.joined(separator: ", "))")
        guard let heard else { return 0 }
        let vocabulary = try? await StoreOpener.open(sweepsScratch: false).store.vocabulary()
        let words = vocabulary?.words ?? []
        let replacements = vocabulary?.replacements ?? []
        let before = DictionaryMatcher(words: words, replacements: replacements).correct(heard)
        let after = DictionaryMatcher(words: words, replacements: replacements, screen: screen)
            .correct(heard)
        print("heard:  \(heard)")
        print("before: \(before)")
        print("after:  \(after)")
        return 0
    }
}
