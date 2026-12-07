import Foundation
import Testing

@testable import Awaaz

extension E2E {
    // ADR 0013 D179
    @Suite @MainActor struct Leaks {
        @Test func everyPageTwiceLeaksNothing() async throws {
            // ADR 0013 D345
            if E2EEnvironment.isGitHubActions {
                try Skip.becauseGitHubActions(
                    "leaks there finds only the system's own App Intents connection cycle")
            }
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
                // ADR 0013 D180
                #expect(status == 0, "leaks exited \(status): \(summary)")
            }
        }

        // ADR 0013 D181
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
