import Foundation
import Testing

// ADR 0012 D66
@Suite(.scan) nonisolated struct LogPrivacyTests {
    static let ids = "take, meeting and recording ids, states and steps"
    static let timings = "timings, counts, levels and the model's settings"
    static let reviewed: [String: SourceScan.Review] = [
        "Awaaz/Take/TakeCoordinator.swift": .init(
            [
                "self.settings.hotkey.logName",
                "reason", "id", "id", "id", "id", "id", "id",
                "reason", "id", "reason", "id", "String(describing: event)",
                "Self.name(of: self.phase)", "self.isPaused ? \", paused\" : \"\"", "stuck.id",
                "self.currentID?.uuidString ?? \"\"", "id", "id",
                "(ContinuousClock.now - pressedAt).milliseconds", "id", "Self.name(of: mode)",
                "locked ? \", locked\" : \"\"", "id",
                "(ContinuousClock.now - started).milliseconds",
                "back == nil ? \", the keys not back\" : \"\"", "id", "id", "Self.name(of: event)",
                "id",
                "Self.name(of: event)", "Self.name(of: before)", "Self.name(of: after)",
                "id == self.currentID ? \"\" : \", in the background\"", "id", "id",
                "(ContinuousClock.now - session.pressedAt).milliseconds", "id", "id", "id", "id",
                "step", "(ContinuousClock.now - released).milliseconds", "id", "id", "id", "id",
                "id", "screen.names.count", "(ContinuousClock.now - started).milliseconds", "id",
                "changed", "before", "after", "id", "changed", "id", "id", "id", "id", "id", "id",
                "reason", "id", "id", "reason", "id", "field?.role ?? \"nothing\"",
                "way.caption", "way.caption", "way.caption",
                "way.caption", "field.print.role", "stayed ?? \"nothing\"", "id",
                "id", "now?.role ?? \"nothing\"", "id", "id", "id", "id",
                "Self.name(of: session.machine.phase)", "id",
                "releaseDeadline.seconds, format: .fixed(precision: 0)", "id",
                "Self.name(of: session.machine.phase)", "request", "id", "id", "id",
                "heard.count", "inText", "id",
                "words.count", "id", "(ContinuousClock.now - started).milliseconds",
                "answer.fallback?.rawValue ?? \"ran\"",
            ],
            "\(ids), timings, word counts, the hotkey's name, refusal reasons, element roles, landing captions and why a cut gave its text back; the screen words before and after only in Dev"
        ),
        "Awaaz/Take/RecognizerLine.swift": .init(
            [
                "failed", "request.id", "releaseDeadline.seconds, format: .fixed(precision: 0)",
                "id", "(ContinuousClock.now - since).milliseconds", "request", "user", "id",
                "releaseDeadline.seconds, format: .fixed(precision: 0)", "user", "id",
            ],
            "\(ids), timings and the put-away deadline"),
        "Awaaz/Take/TextRules.swift": .init(
            ["meeting", "changed"], "a meeting id and a count of changed words"),
        "Awaaz/FixAWord/FixLearning.swift": .init(
            [
                "source.message", "id", "result.take", "result.take", "result.take",
                "result.appName ?? \"?\"", "String(describing: result.ending)", "result.pasted",
                "result.final", "result.take", "result.take", "result.take", "result.take", "take",
                "code", "take", "code", "heard", "written", "take", "code", "notice.message",
                "next.message", "neverLearn ? \", never learn\" : \"\"",
                "restored == nil ? \"\" : \", the one before is back\"",
                "neverLearn ? \", never learn\" : \"\"",
                "restored == nil ? \"\" : \", the one before is back\"",
                "neverLearn ? \", never learn\" : \"\"",
            ],
            "take ids, the app's name, decision codes and notices; the pasted, final, heard and written text only in Dev"
        ),
        "Awaaz/Meetings/MeetingCoordinator.swift": .init(
            [
                "marked", "meeting.id", "id", "words.names.count",
                "(ContinuousClock.now - started).milliseconds", "recording.id", "recording.id",
                "recording.id", "recording.id", "recording.id", "recording.id", "recording.id",
                "recording.id", "dropped, format: .fixed(precision: 1)", "live.id",
                "track.rawValue",
                "recording.id", "recording.id", "recording.id", "id", "meeting", "meeting",
                "meeting",
                "context.people.count", "context.companies.count", "recording.id", "recording.id",
                "recording.id", "recording.id", "left, format: .fixed(precision: 1)",
                "Self.heldLimit", "lost, format: .fixed(precision: 1)",
                "left, format: .fixed(precision: 1)", "live.id", "meeting",
                "allowed.map(String.init) ?? \"unknown\"", "recording.id", "recording.id",
                "meet.everyone.count", "meet.turns.count", "recording.id", "recording.id",
                "meeting", "why.rawValue",
                "meeting", "recording.id",
            ],
            "\(ids), \(timings), the track's name, how many people and companies a call's calendar context names, how many names and speaking marks a Meet call had, seconds of call audio left unheard or lost, the held-audio limit, the system audio check's answer (true, false or unknown), and why a meeting's call lines were not sorted into speakers, a fixed phrase"
        ),
        "Awaaz/Meetings/MeetingCoordinator+Speakers.swift": .init(
            [
                "meeting", "assignment.speakers.count", "named(.meet)", "named(.calendar)",
                "named(.voiceprint)",
                "meeting", "meeting", "meeting", "offered.count", "unnamed", "clear", "last",
                "meeting",
            ],
            "meeting ids, speaker counts, how many speakers Meet, the calendar and voiceprints named and how many the talk suggests a name for"
        ),
        "Awaaz/Meetings/MeetCalls.swift": .init(
            ["record?.roster.count ?? 0", "record?.turns.count ?? 0"],
            "how many names and speaking marks a Meet call had, counts only"),
        "Awaaz/Meetings/SpeakerWorker.swift": .init(
            [
                "PieceQueue.limit", "dropped.seconds, format: .fixed(precision: 1)",
                "dropped.start, format: .fixed(precision: 1)",
                "dropped.end, format: .fixed(precision: 1)",
                "waiting, format: .fixed(precision: 1)", "code.domain", "code.code",
            ],
            "the queue's limit, dropped times and waits, and a failed pass's error domain and code"),
        "Awaaz/Meetings/MeetingsModel.swift": .init(
            ["what"], "the step that failed, a fixed phrase"),
        "Awaaz/Meetings/CallWatcher.swift": .init(
            ["apps.count", "self.calls.count", "self.steady.count"],
            "how many apps are on the microphone, how many calls are seen, and how many apps have held it 2 s, counts only"
        ),
        "Awaaz/History/HistoryModel.swift": .init(["what"], "the step that failed, a fixed phrase"),
        "Awaaz/Take/AudioPump.swift": .init(
            ["takeID", "(ContinuousClock.now - pressedAt).milliseconds", "takeID", "takeID"],
            "take ids and the first audio's delay"),
        "Awaaz/Take/TakeSamples.swift": .init(["id"], "a take id"),
        "Awaaz/Tools/Replay.swift": .init(
            ["id", "id", "opened.custody.rawValue", "id"],
            "replay ids and the store's custody, a command line tool"),
        "Awaaz/MenuBar/MenuBarIcon.swift": .init(["name + suffix"], "the name of a bundled image"),
        "Awaaz/Reliability/HangWatchdog.swift": .init(
            [
                "file.path(percentEncoded: false)", "file.path(percentEncoded: false)",
                "file.path(percentEncoded: false)",
            ], "where a sample or memory report was written, in the app's own folder"),
        "Awaaz/Reliability/CrashNotice.swift": .init(
            [
                "latest.reason", "cause ?? \"no report found\"",
                "report?.url.path(percentEncoded: false) ?? \"none\"", "error.localizedDescription",
            ], "the crash's reason and cause, the system report's path, and a read error"),
        "Awaaz/Reliability/CrashRelaunch.swift": .init(
            ["tool", "reason"], "the relaunch tool and why it refused"),
        "Awaaz/E2E/E2EMode.swift": .init(
            ["root.path(percentEncoded: false)"], "the throwaway E2E folder, in E2E builds only"),
        "AwaazAudio/SourceSwitch.swift": .init(
            [
                "self.name", "self.name", "ContinuousClock.now - began", "self.name",
                "ContinuousClock.now - began", "self.name", "what", "self.name", "what",
                "self.name", "what",
            ], "the track's name, timings and a fixed phrase"),
        "AwaazAudio/OtherAudioMuter.swift": .init(
            [
                "String(describing: decision)", "String(describing: route)",
                "Int((ContinuousClock.now - began) / .milliseconds(1))", "sparing.count", "status",
                "status",
            ], "the output route, the decision, counts and statuses"),
        "AwaazAudio/MicrophoneCapture.swift": .init(
            [
                "running == nil ? \"nothing running\" : \"waiting out the tail\"",
                "String(describing: wanted.transport)", "String(describing: device.transport)",
                "ContinuousClock.now - started", "ContinuousClock.now - started",
                "Int(queued / .milliseconds(1))",
            ], "the device's transport, the state and timings"),
        "AwaazAudio/TrackMicrophone.swift": .init(
            ["String(describing: device.transport)"], "the device's transport"),
        "AwaazAudio/TrackCapture.swift": .init(["self.name"], "the track's name"),
        "AwaazAudio/InputUse.swift": .init(
            ["signal.name", "status"],
            "a failed listener's audio object number, its four-letter property and scope codes, and its OSStatus code"
        ),
        "AwaazAudio/SystemAudioGrant.swift": .init(
            ["describe(output.format)", "output", "tapped"],
            "the sample format of the default output and of the tap (rate, channels, bit depth, float or integer), never a device's name"
        ),
        "AwaazHotkey/HotkeyMonitor.swift": .init(
            ["self.hotkey.logName", "unit"],
            "the hotkey's name and the unit a key's timestamp held"),
        "AwaazInsert/FieldWatchEngine.swift": .init(
            [
                "take", "take", "take", "take", "item.take", "item.take", "watch.take",
                "stop.rawValue",
            ], "take ids, unit counts and why a watch ended"),
        "AwaazInsert/Undoer.swift": .init(["reason"], "why an undo was refused, a fixed phrase"),
        "AwaazParakeet/UnifiedRecognizer.swift": .init(
            [
                "self.latency.rawValue",
                "self.readiness == .preparing ? \"still loading\" : \"not loaded\"",
                "self.latency.rawValue", "end - windowStart, format: .fixed(precision: 1)",
                "(ContinuousClock.now - began).seconds * 1000, format: .fixed(precision: 0)",
                "rolling.commit.until, format: .fixed(precision: 2)",
                "(ContinuousClock.now - called).seconds * 1000, format: .fixed(precision: 0)",
                "AudioLevel.loudestWindow(of: current.samples, sampleRate: SpeechAudio.sampleRate), format: .fixed(precision: 1)",
                "Double(current.samples.count - early.heard) / SpeechAudio.sampleRate * 1000, format: .fixed(precision: 0)",
                "(ContinuousClock.now - called).seconds * 1000, format: .fixed(precision: 0)",
                "(caughtUp - called).seconds * 1000, format: .fixed(precision: 0)",
                "(padded - caughtUp).seconds * 1000, format: .fixed(precision: 0)",
                "(ContinuousClock.now - padded).seconds * 1000, format: .fixed(precision: 0)",
                "heard == nil ? \"not used\" : \"used\"",
                "(ContinuousClock.now - streamed).seconds * 1000, format: .fixed(precision: 0)",
                "(ContinuousClock.now - called).seconds * 1000, format: .fixed(precision: 0)",
                "end - start, format: .fixed(precision: 1)", "end, format: .fixed(precision: 1)",
                "(ContinuousClock.now - started).seconds * 1000, format: .fixed(precision: 0)",
                "end, format: .fixed(precision: 1)",
                "(ContinuousClock.now - started).seconds * 1000, format: .fixed(precision: 0)",
                "(ContinuousClock.now - started).seconds * 1000, format: .fixed(precision: 0)",
                "(ContinuousClock.now - last.at).seconds * 1000, format: .fixed(precision: 0)",
                "loudest, format: .fixed(precision: 1)",
                "Double(current.samples.count) / SpeechAudio.sampleRate, format: .fixed(precision: 1)",
                "source", "latency?.rawValue ?? \"?\"",
                "(loaded - started).seconds, format: .fixed(precision: 1)",
                "(ContinuousClock.now - loaded).seconds, format: .fixed(precision: 1)",
                "latency.rawValue",
                "(ContinuousClock.now - started).seconds, format: .fixed(precision: 1)",
                "words.map { String($0.count) } ?? \"none\"",
            ], "\(timings), and which pass was used"),
        "AwaazParakeet/ModelHome.swift": .init(
            ["entry.lastPathComponent"], "the name of a model folder this build no longer ships"),
        "AwaazParakeet/Download/ModelDownloader.swift": .init(
            ["digest", "entry"], "a model archive's digest and the name of an older model"),
        "AwaazSpeech/AppleSpeechRecognizer.swift": .init(
            ["resolved.identifier", "locale.identifier", "resolved.identifier"],
            "the locales asked for and used"),
        "AwaazSpeakers/SpeakerPass.swift": .init(
            [
                "sorting.speakers", "end, format: .fixed(precision: 1)", "self.findings.windows",
                "self.feed.skipped",
            ], "voice and window counts and the time sorted"),
        "AwaazRemote/RemoteServer.swift": .init(["peerUser"], "the user id of a refused peer"),
        "AwaazStore/TakeStore.swift": .init(
            ["take.id.uuidString", "id.uuidString", "id.uuidString"], "take ids"),
        "AwaazStore/TakeStore+Meetings.swift": .init(
            [
                "meeting.id.uuidString", "id.uuidString", "state.rawValue",
                "meeting.id.uuidString", "meeting.uuidString", "track.rawValue",
                "meeting.uuidString", "id.uuidString",
            ], "meeting and take ids, states and tracks"),
        "AwaazStore/TakeStore+DeleteAll.swift": .init(
            ["file.lastPathComponent"], "the name of an audio file not removed"),
        "AwaazStore/TakeStore+Retention.swift": .init(
            ["file.lastPathComponent"], "the name of an audio file removed"),
        "AwaazStore/FolderLock.swift": .init(
            ["url.path(percentEncoded: false)", "path", "path"],
            "the store's folder, in the app's own data"),
        "AwaazRelaunch/RelaunchWatch.swift": .init(
            ["reason", "reason", "reason", "error", "error.localizedDescription"],
            "why the relaunch refused or failed"),
    ]

    static let textNames: Set<String> = [
        "text", "heard", "written", "typed", "pasted", "final", "raw", "before", "after",
        "original", "replacement", "words", "word", "phrase", "line", "field", "screen", "value",
        "string", "transcript", "spoken",
    ]

    static func uncommented(_ text: String) -> String {
        CommentLexer.swift(text).text.joined(separator: "\n")
    }

    static func publicValues(in text: String) -> [String] {
        let code = uncommented(text)
        return code.matches(of: SourceScan.regex(#"privacy\s*:\s*\.public\b"#)).map { match in
            var depth = 0
            var index = match.range.lowerBound
            while index > code.startIndex {
                index = code.index(before: index)
                if code[index] == ")" { depth += 1 }
                if code[index] == "(" {
                    if depth == 0 { break }
                    depth -= 1
                }
            }
            let inside = code[code.index(after: index)..<match.range.lowerBound]
            var value = SourceScan.tidy(String(inside))
            if value.hasSuffix(",") { value.removeLast() }
            return value
        }
    }

    static func isDev(_ header: String) -> Bool {
        let last = header.split(separator: "\n").last ?? ""
        return last.contains(
            SourceScan.regex(#"^\s*(else\s+)?if\b.*\b(AppFlavor\.current|flavor)\s*==\s*\.dev\b"#))
    }

    // ADR 0012 D67
    static func publicTextOutsideDev(in text: String) -> [String] {
        let code = uncommented(text)
        let structure = SourceScan.code(text)
        var found: [String] = []
        let value = #/\\\(\s*(?<path>[\w.]+?)\s*(?:,\s*format:[^,)]*)?,\s*privacy:\s*\.public\s*\)/#
        for match in code.matches(of: value) {
            let name = String(match.output.path.split(separator: ".").last ?? "")
            guard Self.textNames.contains(name) else { continue }
            let line = code[..<match.range.lowerBound].count { $0 == "\n" }
            let offset = structure.components(separatedBy: "\n").prefix(line).reduce(0) {
                $0 + $1.utf8.count + 1
            }
            if !SourceScan.headers(around: offset, in: structure).contains(where: isDev) {
                found.append(String(match.output.path))
            }
        }
        return found
    }

    @Test func publicTextOutsideADevBranchIsFound() {
        let code = """
            func a() {
                logger.info("take \\(id, privacy: .public) has \\(text.count, privacy: .public) characters")
                if AppFlavor.current == .dev {
                    logger.notice("before [\\(result.pasted, privacy: .public)] after [\\(result.final, privacy: .public)]")
                } else {
                    logger.notice("heard \\(heard, privacy: .public)")
                }
                logger.info("wrote \\(written, privacy: .private)")
                logger.info("wrote \\(written, privacy: .public)")
                // logger.info("wrote \\(written, privacy: .public)")
            }
            """
        #expect(Self.publicTextOutsideDev(in: code) == ["heard", "written"])
    }

    @Test func aPublicValueIsNamedByWhatItLogs() {
        let code = """
            logger.info("take \\(id, privacy: .public) took \\(String(format: "%.2f", seconds), privacy: .public)")
            logger.info(
                "rate \\(rate,
                    format: .fixed(precision: 1), privacy: .public)")
            // logger.info("wrote \\(written, privacy: .public)")
            """
        #expect(
            Self.publicValues(in: code) == [
                "id", #"String(format: "%.2f", seconds)"#, "rate, format: .fixed(precision: 1)",
            ])
    }

    @Test func aPublicValueSwappedInAtTheSameCountIsFound() {
        let reviewed = ["A.swift": SourceScan.Review(["id", "seconds"], "ids and timings")]
        let swapped = """
            logger.info("take \\(id, privacy: .public) heard \\(heard.count, privacy: .public)")
            """
        let found = ["A.swift": Self.publicValues(in: swapped)]
        #expect(
            SourceScan.differences(found, reviewed, rule: "r", list: "LogPrivacyTests").count == 2)
    }

    static func found() throws -> [String: [String]] {
        var found: [String: [String]] = [:]
        for file in SourceScan.files() {
            let values = Self.publicValues(in: try SourceScan.text(of: file))
            if !values.isEmpty { found[file] = values }
        }
        return found
    }

    @Test func everyPublicLogValueIsReviewed() throws {
        for difference in SourceScan.differences(
            try Self.found(), Self.reviewed,
            rule:
                "it is logged with privacy: .public, and logs keep private data redacted (ADR 0012 D66)",
            list: "LogPrivacyTests")
        {
            Issue.record(Comment(rawValue: difference))
        }
    }

    @Test func publicTextIsLoggedOnlyInDev() throws {
        for file in SourceScan.files() {
            for value in Self.publicTextOutsideDev(in: try SourceScan.text(of: file)) {
                Issue.record(
                    "\(file) logs \(value) with privacy: .public outside an AppFlavor.current == .dev branch; what was heard, typed or on screen is public only in Awaaz Dev (ADR 0012 D67)"
                )
            }
        }
    }
}
