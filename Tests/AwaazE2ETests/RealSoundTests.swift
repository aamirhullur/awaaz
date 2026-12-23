import Foundation
import Testing

@testable import Awaaz

extension E2E {
    @Suite @MainActor struct RealSound {
        nonisolated static let probe = ProcessInfo.processInfo.environment["AWAAZ_PROBE"]
        static var out: URL { URL(filePath: probe ?? "/").appending(path: "out/take") }

        static func add(_ line: String, to name: String) {
            let file = out.appending(path: name)
            let earlier = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
            try? (earlier + line + "\n").write(to: file, atomically: true, encoding: .utf8)
        }

        static func mark(_ label: String) {
            add("\(label)=\(Date.now.timeIntervalSince1970)", to: "marks.txt")
        }

        static func start(_ command: String) throws -> Process {
            let process = Process()
            process.executableURL = URL(filePath: "/bin/bash")
            process.arguments = ["-c", "exec \(command)"]
            process.currentDirectoryURL = URL(filePath: probe ?? "/")
            try process.run()
            return process
        }

        static func player(_ app: String, _ rest: String) throws -> Process {
            let log = "out/take/\(app)-\(UUID().uuidString.prefix(4)).txt"
            return try start("out/bin/\(app).app/Contents/MacOS/\(app) \(rest) > \(log) 2>&1")
        }

        static func sleep(until time: Double) async throws {
            let left = time - Date.now.timeIntervalSince1970
            if left > 0 { try await Task.sleep(for: .seconds(left)) }
        }

        static func take(
            _ name: String, _ app: AppSession, from: Double, to: Double, timeout: Duration
        ) async throws {
            let before = app.landings.count
            try await sleep(until: from)
            app.keys(.press)
            mark("\(name)-press")
            try await sleep(until: to)
            app.keys(.release)
            mark("\(name)-release")
            try await Wait.until("the \(name) take to land", timeout: timeout) {
                app.landings.count > before
            }
            add("\(name): \(app.landings.last ?? "")", to: "typed.txt")
        }

        @Test(.enabled(if: probe != nil))
        func aVideoInHeadphonesGoesQuietDuringATakeAndACallDoesNot() async throws {
            let lines = try JSONDecoder().decode(
                [[Double]].self, from: Data(contentsOf: Self.out.appending(path: "lines.json")))
            try await withApp(
                opensWindow: false,
                arguments: { _ in [E2EMode.realSoundFlag, E2EMode.holdToTalkFlag] }
            ) { app in
                let voice = "out/take/voice.wav --device \"$MIC_UID\""
                try await Task.sleep(for: .seconds(40))
                var heard = false
                var tries = 0
                var speaker = try Self.player("Voice", voice)
                while !heard, tries < 6 {
                    tries += 1
                    speaker.terminate()
                    speaker.waitUntilExit()
                    speaker = try Self.player("Voice", voice)
                    let start = Date.now.timeIntervalSince1970 + 0.3
                    do {
                        try await Self.take(
                            "warmup\(tries)", app, from: start + lines[0][0] - 0.4,
                            to: start + lines[0][1] + 0.4, timeout: .seconds(45))
                        heard = true
                    } catch {
                        Self.add("warmup \(tries): \(error)", to: "warmup.txt")
                    }
                }
                try #require(heard)
                speaker.terminate()
                speaker.waitUntilExit()

                let phones = try Self.start(
                    "out/bin/rec \"$AWAAZ_PROBE_OUT\" 34 out/take/headphones.f32 > out/take/headphones.txt"
                )
                let microphone = try Self.start(
                    "out/bin/rec \"$AWAAZ_PROBE_MIC\" 34 out/take/microphone.f32 > out/take/microphone.txt"
                )
                try await Task.sleep(for: .seconds(1))
                let video = try Self.player("Video", "out/video.wav --loop --seconds 31")
                speaker = try Self.player("Voice", voice)
                let began = Date.now.timeIntervalSince1970 + 0.3
                Self.mark("video-starts")
                try await Self.take(
                    "first", app, from: began + lines[0][0] - 0.4, to: began + lines[0][1] + 0.4,
                    timeout: .seconds(60))
                try await Self.take(
                    "late-press", app, from: began + lines[1][0] + 0.35,
                    to: began + lines[1][1] + 0.4, timeout: .seconds(60))
                try await Self.sleep(until: began + lines[2][0] - 2.5)
                let call = try Self.player("Call", "out/call.wav --loop --mic --seconds 12")
                Self.mark("call-starts")
                try await Self.take(
                    "on-a-call", app, from: began + lines[2][0] + 0.35,
                    to: began + lines[2][1] + 0.4, timeout: .seconds(60))
                microphone.waitUntilExit()
                phones.waitUntilExit()
                for process in [video, call, speaker] where process.isRunning {
                    process.terminate()
                }
            }
        }
    }
}
