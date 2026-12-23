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

        nonisolated static let many = ProcessInfo.processInfo.environment["AWAAZ_PROBE_MANY"] == "1"
        nonisolated static let rapid =
            ProcessInfo.processInfo.environment["AWAAZ_PROBE_MANY"] == "3"
        nonisolated static let idle =
            rapid || ProcessInfo.processInfo.environment["AWAAZ_PROBE_MANY"] == "2"

        nonisolated static let versus =
            ProcessInfo.processInfo.environment["AWAAZ_PROBE_MANY"] == "4"

        nonisolated static let escaped =
            ProcessInfo.processInfo.environment["AWAAZ_PROBE_MANY"] == "5"

        nonisolated static let smallWords =
            ProcessInfo.processInfo.environment["AWAAZ_PROBE_MANY"] == "6"

        @Test(.enabled(if: probe != nil && smallWords))
        func aNameInTheDictionaryLeavesTheSmallWordsThatSpellIt() async throws {
            let lines = try JSONDecoder().decode(
                [[Double]].self, from: Data(contentsOf: Self.out.appending(path: "lines.json")))
            for kind in ["old", "new"] {
                try await withApp(
                    arguments: { _ in
                        [E2EMode.realSoundFlag, E2EMode.holdToTalkFlag]
                            + (kind == "old" ? ["--probe-old-join"] : [])
                    }
                ) { app in
                    try await app.show(.dictionary)
                    for word in ["Tobe", "Didi", "Onshape"] {
                        let sheet = try await Dictionary.openAddWord(app)
                        try app.enter(
                            word,
                            into: try await app.element(
                                .id("dictionary.addWord.written"), in: sheet))
                        try await app.confirmSheet(
                            "dictionary.addWord.sheet", button: "dictionary.addWord.confirm")
                        _ = try await Dictionary.row(app, "word:\(word)")
                    }
                    try await app.screenshot(
                        "dictionary-\(kind)", window: try await app.mainWindow(),
                        comparesWithReference: false)
                    try await Task.sleep(for: .seconds(45))
                    for index in 0..<(lines.count * 3) {
                        let line = index % lines.count
                        let length = lines[line][1] - lines[line][0]
                        let before = app.landings.count
                        app.keys(.press)
                        let voice = try await Self.speak(line)
                        try await Self.sleep(until: voice + length + 0.5)
                        app.keys(.release)
                        try? await Wait.until("take \(index) to land", timeout: .seconds(20)) {
                            app.landings.count > before
                        }
                        let typed =
                            app.landings.count > before ? app.landings.last ?? "" : "(nothing)"
                        Self.add("\(kind) take \(index) line\(line): \(typed)", to: "typed.txt")
                        try await Task.sleep(for: .seconds(1.5))
                    }
                }
            }
        }

        static func speak(_ line: Int) async throws -> Double {
            let log = "Voice-\(UUID().uuidString.prefix(4)).txt"
            _ = try start(
                "out/bin/Voice.app/Contents/MacOS/Voice out/take/line\(line).wav --device \"$MIC_UID\" > out/take/\(log) 2>&1"
            )
            return try await Wait.value("the voice to start", timeout: .seconds(10)) {
                let text = try String(contentsOf: out.appending(path: log), encoding: .utf8)
                return text.split(separator: "\n").first { $0.hasPrefix("play true at ") }
                    .flatMap { Double($0.dropFirst("play true at ".count)) }
            }
        }

        @Test(.enabled(if: probe != nil && many))
        func aCallPlaysThroughManyTakes() async throws {
            let lines = try JSONDecoder().decode(
                [[Double]].self, from: Data(contentsOf: Self.out.appending(path: "lines.json")))
            try await withApp(
                opensWindow: false,
                arguments: { _ in [E2EMode.realSoundFlag, E2EMode.holdToTalkFlag] }
            ) { app in
                try await Task.sleep(for: .seconds(45))
                let phones = try Self.start(
                    "out/bin/rec \"$AWAAZ_PROBE_OUT\" 420 out/take/headphones.f32 > out/take/headphones.txt"
                )
                let microphone = try Self.start(
                    "out/bin/rec \"$AWAAZ_PROBE_MIC\" 420 out/take/microphone.f32 > out/take/microphone.txt"
                )
                let call = try Self.player("Call", "out/call.wav --loop --mic --seconds 415")
                try await Task.sleep(for: .seconds(4))
                var order = ["none", "none"]
                for _ in 0..<12 {
                    order += Bool.random() ? ["mute", "none"] : ["none", "mute"]
                }
                for (index, kind) in order.enumerated() {
                    let video =
                        kind == "mute"
                        ? try Self.player("Video", "out/video.wav --loop --seconds 60") : nil
                    try await Task.sleep(for: .seconds(1.5))
                    let line = index % 3
                    let length = lines[line][1] - lines[line][0]
                    let before = app.landings.count
                    let voice = try await Self.speak(line)
                    try await Self.sleep(until: voice + 0.35)
                    let press = Date.now.timeIntervalSince1970
                    app.keys(.press)
                    try await Self.sleep(until: voice + length + 0.5)
                    let release = Date.now.timeIntervalSince1970
                    app.keys(.release)
                    try? await Wait.until("take \(index) to land", timeout: .seconds(20)) {
                        app.landings.count > before
                    }
                    let typed = app.landings.count > before ? app.landings.last ?? "" : "(nothing)"
                    Self.add(
                        "voice \(kind) \(voice)\npress \(kind) \(press)\nrelease \(kind) \(release)",
                        to: "calls.txt")
                    Self.add("\(index) \(kind) line\(line): \(typed)", to: "typed.txt")
                    try await Task.sleep(for: .seconds(1.5))
                    video?.terminate()
                }
                for process in [call, phones, microphone] { process.terminate() }
            }
        }

        @Test(.enabled(if: probe != nil && escaped))
        func aTakeAfterACancelledOneHasOnlyItsOwnWords() async throws {
            let lines = try JSONDecoder().decode(
                [[Double]].self, from: Data(contentsOf: Self.out.appending(path: "lines.json")))
            try await withApp(
                opensWindow: false,
                arguments: { _ in [E2EMode.realSoundFlag, E2EMode.holdToTalkFlag] }
            ) { app in
                try await Task.sleep(for: .seconds(45))
                Self.add("busy from here", to: "headphones.txt")
                for index in 0..<12 {
                    let dropped = index % 3
                    let line = (index + 1) % 3
                    let before = app.landings.count
                    app.keys(.press)
                    let first = try await Self.speak(dropped)
                    try await Self.sleep(until: first + lines[dropped][1] - lines[dropped][0])
                    app.keys(.escape, .release)
                    try await Task.sleep(for: .seconds(0.6))
                    app.keys(.press)
                    let voice = try await Self.speak(line)
                    try await Self.sleep(until: voice + lines[line][1] - lines[line][0] + 0.5)
                    app.keys(.release)
                    try? await Wait.until("take \(index) to land", timeout: .seconds(20)) {
                        app.landings.count > before
                    }
                    try await Task.sleep(for: .seconds(1))
                    let typed = app.landings.dropFirst(before).joined(separator: " | ")
                    Self.add(
                        "\(index): said line\(dropped) and pressed Escape, then said line\(line), typed: \(typed.isEmpty ? "(nothing)" : typed)",
                        to: "typed.txt")
                }
            }
        }

        @Test(.enabled(if: probe != nil && versus))
        func theNewFinishBesideTheOldOne() async throws {
            let lines = try JSONDecoder().decode(
                [[Double]].self, from: Data(contentsOf: Self.out.appending(path: "lines.json")))
            for (round, kind) in ["old", "new", "new", "old", "old", "new"].enumerated() {
                try await withApp(
                    opensWindow: false,
                    arguments: { _ in
                        [E2EMode.realSoundFlag, E2EMode.holdToTalkFlag]
                            + (kind == "old" ? ["--probe-old-finish"] : [])
                    }
                ) { app in
                    try await Task.sleep(for: .seconds(45))
                    for index in 0..<10 {
                        let line = index % 3
                        let length = lines[line][1] - lines[line][0]
                        let before = app.landings.count
                        let voice = try await Self.speak(line)
                        app.keys(.press)
                        try await Self.sleep(until: voice + length + 0.5)
                        app.keys(.release)
                        let released = Date.now.timeIntervalSince1970
                        try? await Wait.until("take \(index) to land", timeout: .seconds(20)) {
                            app.landings.count > before
                        }
                        let took = Int((Date.now.timeIntervalSince1970 - released) * 1000)
                        let typed =
                            app.landings.count > before ? app.landings.last ?? "" : "(nothing)"
                        Self.add(
                            "round \(round) \(kind) take \(index) \(took) ms line\(line): \(typed)",
                            to: "typed.txt")
                        try await Task.sleep(for: .seconds(2))
                    }
                }
            }
        }

        @Test(.enabled(if: probe != nil && idle))
        func aTakeAfterAPause() async throws {
            let lines = try JSONDecoder().decode(
                [[Double]].self, from: Data(contentsOf: Self.out.appending(path: "lines.json")))
            try await withApp(
                opensWindow: false,
                arguments: { _ in [E2EMode.realSoundFlag, E2EMode.holdToTalkFlag] }
            ) { app in
                try await Task.sleep(for: .seconds(45))
                let pauses =
                    Self.rapid
                    ? [Int](repeating: 0, count: 12) : [0, 3, 3, 40, 3, 90, 3, 180, 3, 20, 3]
                for (index, pause) in pauses.enumerated() {
                    try await Task.sleep(for: .seconds(pause))
                    let line = index % 3
                    let length = lines[line][1] - lines[line][0]
                    let before = app.landings.count
                    if Self.rapid { app.keys(.press) }
                    let voice = try await Self.speak(line)
                    if !Self.rapid { app.keys(.press) }
                    try await Self.sleep(until: voice + length + 0.5)
                    app.keys(.release)
                    try? await Wait.until("take \(index) to land", timeout: .seconds(20)) {
                        app.landings.count > before
                    }
                    let typed = app.landings.count > before ? app.landings.last ?? "" : "(nothing)"
                    Self.add(
                        "\(voice) after \(pause) s, line\(line): \(typed)", to: "typed.txt")
                }
            }
        }

        @Test(.enabled(if: probe != nil && !many && !idle && !versus && !escaped && !smallWords))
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
