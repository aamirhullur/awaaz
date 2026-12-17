import Foundation
import Testing

// ADR 0013 D333
nonisolated enum Skip {
    static let fileName = "skipped.tsv"

    // ADR 0013 D143
    static func becauseFullScreen(_ app: String) throws -> Never {
        try skip(
            group: "window tests did not run: a full-screen app is in front (\(app))",
            comment:
                "skipped: \(app) is full screen, so the main window would open on another Space where"
                + " Accessibility cannot see it; run window suites with no full-screen app in front"
        )
    }

    // ADR 0013 D342
    static func unlessThePersonIsAway() throws {
        if let refusal = Pointer.check() { try becausePointerRefused(refusal) }
    }

    // ADR 0013 D342
    static func becausePointerRefused(_ refusal: Presence.Refusal) throws -> Never {
        try skip(
            group: "pointer tests did not run: the person may be at the Mac",
            comment: "skipped: " + reason(refusal))
    }

    static func reason(_ refusal: Presence.Refusal) -> String {
        switch refusal {
        case .cannotListen:
            "the test cannot listen for the person's input (no event tap), so it does not move"
                + " the pointer"
        case .neverAway:
            "no check found the person away for \(Int(Presence.needed / 60)) min, so the test"
                + " does not move the pointer"
        case .away(let seconds, let by):
            "the person used the Mac \(seconds) s ago"
                + (by.map { " (event type \($0.type) from process \($0.pid))" } ?? "")
                + "; tests that move the pointer or click wait until nobody has touched it for"
                + " \(Int(Presence.needed / 60)) min"
        case .secureInput:
            "an app turned on secure keyboard entry during the run, which hides the person's keys"
                + " from the test, so the test stops moving the pointer"
        case .personBack(let stranger?):
            "the person touched the keyboard or mouse during the run (first unmarked event: type"
                + " \(stranger.type) from process \(stranger.pid)), so the test stops moving the"
                + " pointer"
        case .personBack(nil):
            "the system saw input during the run that the test did not post, so the test stops"
                + " moving the pointer"
        case .cannotPost:
            "the system did not make the pointer event, so the test posts none of its events"
        }
    }

    static func becauseNoEffect(
        _ what: String, within timeout: Duration, reason: String
    ) throws
        -> Never
    {
        try skip(
            group: "tests stopped early: the app in the background did not answer (\(reason))",
            comment: "skipped: no \(what) within \(timeout); \(reason)")
    }

    // ADR 0013 D446
    static func becauseAnAppIsInFront(_ pid: pid_t) throws -> Never {
        try skip(
            group: "tests that need no app in front did not run (an app is in front)",
            comment:
                "skipped: process \(pid) is the focused app, so a press would read it at once instead"
                + " of waiting for an app to come to the front")
    }

    static func becauseGitHubActions(_ reason: String) throws -> Never {
        try skip(
            group: "tests did not run on the GitHub runner (\(reason))",
            comment: "skipped on the GitHub runner: \(reason)")
    }

    // ADR 0013 D344
    static let uncomparedFileName = "uncompared.tsv"

    static func notCompared(_ screenshot: String, because reason: String) throws {
        try record(
            line(group: screenshot, test: reason, comment: ""), in: E2EEnvironment.artifacts,
            file: uncomparedFileName)
    }

    static func line(group: String, test: String, comment: String) -> String {
        [group, test, comment].map { field in
            field.replacing("\t", with: " ").replacing("\n", with: " ")
        }.joined(separator: "\t") + "\n"
    }

    private static func skip(group: String, comment: String) throws -> Never {
        let test = Test.current.map { String(describing: $0.id) } ?? "unknown test"
        try record(line(group: group, test: test, comment: comment), in: E2EEnvironment.artifacts)
        try Test.cancel(Comment(rawValue: comment))
    }

    static func record(_ line: String, in folder: URL, file name: String = fileName) throws {
        let file = folder.appending(path: name)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) {
                try Data().write(to: file)
            }
            let handle = try FileHandle(forWritingTo: file)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(line.utf8))
        } catch {
            throw E2EError(
                "could not record a skip in \(file.path(percentEncoded: false)), so the run could not"
                    + " say why the test did not run: \(error)")
        }
    }
}
