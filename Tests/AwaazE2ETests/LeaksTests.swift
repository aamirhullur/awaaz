import Foundation
import Testing

@testable import Awaaz

extension E2E {
    /// No memory leaks after the window has shown every page, twice: `leaks` scans the live
    /// app's heap for blocks nothing points to any more. The E2E app is signed to let it
    /// attach (script/build.sh); Awaaz and Awaaz Dev are not, and are never scanned, as the
    /// scan suspends the app and its watchdog would take that for a freeze.
    @Suite @MainActor struct Leaks {
        @Test func everyPageTwiceLeaksNothing() async throws {
            try await withApp { app in
                for _ in 0..<2 {
                    for page in Page.allCases {
                        try await app.show(page)
                    }
                }
                let (status, report) = try Self.leaks(of: app.pid)
                let summary =
                    report.split(separator: "\n")
                    .first { $0.contains("leaks for") }.map(String.init) ?? "no summary"
                if status != 0 {
                    let file = app.artifacts.appending(path: "leaks.txt")
                    try? report.write(to: file, atomically: true, encoding: .utf8)
                    Issue.record("\(summary); the report is in \(file.path(percentEncoded: false))")
                }
                // 1 is leaks found; anything else is leaks failing to scan, which is no pass.
                #expect(status == 0, "leaks exited \(status): \(summary)")
            }
        }

        /// Runs `leaks` on `pid`: its exit status, 0 for none and 1 for some, and its report.
        private static func leaks(of pid: pid_t) throws -> (Int32, String) {
            let process = Process()
            process.executableURL = URL(filePath: "/usr/bin/leaks")
            process.arguments = ["\(pid)"]
            let output = Pipe()
            process.standardOutput = output
            process.standardError = output
            try process.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return (process.terminationStatus, String(decoding: data, as: UTF8.self))
        }
    }
}
