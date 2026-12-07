import Foundation
import Testing

// ADR 0012 D66
@Suite nonisolated struct LogPrivacyTests {
    static let ids = "take, meeting and recording ids, states and steps"
    static let timings = "timings, counts, levels and the model's settings"
    static let reviewed: [String: (count: Int, why: String)] = [
        "Awaaz/Take/TakeCoordinator.swift": (
            82,
            "\(ids), timings, the hotkey's name, refusal reasons, element roles and landing captions; the screen words before and after only in Dev"
        ),
        "Awaaz/FixAWord/FixLearning.swift": (
            28,
            "take ids, the app's name, decision codes and notices; the pasted, final, heard and written text only in Dev"
        ),
        "Awaaz/Meetings/MeetingCoordinator.swift": (26, "\(ids), \(timings), the track's name"),
        "Awaaz/Meetings/MeetingCoordinator+Speakers.swift": (4, "meeting ids and speaker counts"),
        "Awaaz/Meetings/SpeakerWorker.swift": (5, "the queue's limit, dropped times and waits"),
        "Awaaz/Meetings/MeetingsModel.swift": (1, "the step that failed, a fixed phrase"),
        "Awaaz/History/HistoryModel.swift": (1, "the step that failed, a fixed phrase"),
        "Awaaz/Take/AudioPump.swift": (4, "take ids and the first audio's delay"),
        "Awaaz/Take/TakeSamples.swift": (1, "a take id"),
        "Awaaz/Tools/Replay.swift": (4, "replay ids and the store's custody, a command line tool"),
        "Awaaz/MenuBar/MenuBarIcon.swift": (1, "the name of a bundled image"),
        "Awaaz/Reliability/HangWatchdog.swift": (
            3, "where a sample or memory report was written, in the app's own folder"
        ),
        "Awaaz/Reliability/CrashNotice.swift": (
            4, "the crash's reason and cause, the system report's path, and a read error"
        ),
        "Awaaz/Reliability/CrashRelaunch.swift": (2, "the relaunch tool and why it refused"),
        "Awaaz/E2E/E2EMode.swift": (1, "the throwaway E2E folder, in E2E builds only"),
        "Awaaz/Pages/Apps/ProfilesModel.swift": (1, "an app's bundle id"),
        "AwaazAudio/SourceSwitch.swift": (11, "the track's name, timings and a fixed phrase"),
        "AwaazAudio/OtherAudioMuter.swift": (
            6, "the output route, the decision, counts and statuses"
        ),
        "AwaazAudio/MicrophoneCapture.swift": (5, "the device's transport, the state and timings"),
        "AwaazAudio/TrackMicrophone.swift": (1, "the device's transport"),
        "AwaazAudio/TrackCapture.swift": (1, "the track's name"),
        "AwaazHotkey/HotkeyMonitor.swift": (1, "the hotkey's name"),
        "AwaazInsert/FieldWatchEngine.swift": (8, "take ids, unit counts and why a watch ended"),
        "AwaazInsert/Undoer.swift": (1, "why an undo was refused, a fixed phrase"),
        "AwaazParakeet/UnifiedRecognizer.swift": (30, "\(timings), and which pass was used"),
        "AwaazParakeet/ModelHome.swift": (
            1, "the name of a model folder this build no longer ships"
        ),
        "AwaazParakeet/Download/ModelDownloader.swift": (
            2, "a model archive's digest and the name of an older model"
        ),
        "AwaazSpeech/AppleSpeechRecognizer.swift": (3, "the locales asked for and used"),
        "AwaazSpeakers/SpeakerPass.swift": (4, "voice and window counts and the time sorted"),
        "AwaazRemote/RemoteServer.swift": (1, "the user id of a refused peer"),
        "AwaazStore/TakeStore.swift": (3, "take ids"),
        "AwaazStore/TakeStore+Meetings.swift": (10, "meeting and take ids, states and tracks"),
        "AwaazStore/TakeStore+Retention.swift": (1, "the name of an audio file removed"),
        "AwaazStore/FolderLock.swift": (3, "the store's folder, in the app's own data"),
        "AwaazRelaunch/RelaunchWatch.swift": (5, "why the relaunch refused or failed"),
    ]

    static let textNames: Set<String> = [
        "text", "heard", "written", "typed", "pasted", "final", "raw", "before", "after",
        "original", "replacement", "words", "word", "phrase", "line", "field", "screen", "value",
        "string", "transcript", "spoken",
    ]

    static func publicCount(in text: String) -> Int {
        text.components(separatedBy: "\n").filter {
            !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//")
        }.reduce(0) { $0 + $1.matches(of: SourceScan.regex(#"privacy:\s*\.public\b"#)).count }
    }

    static func isDev(_ header: String) -> Bool {
        let last = header.split(separator: "\n").last ?? ""
        return last.contains(
            SourceScan.regex(#"^\s*(else\s+)?if\b.*\b(AppFlavor\.current|flavor)\s*==\s*\.dev\b"#))
    }

    // ADR 0012 D67
    static func publicTextOutsideDev(in text: String) -> [String] {
        let lines = text.components(separatedBy: "\n")
        let code = lines.map { line -> String in
            line.trimmingCharacters(in: .whitespaces).hasPrefix("//") ? "" : line
        }.joined(separator: "\n")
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

    @Test func everyPublicLogValueIsReviewed() throws {
        var found: [String: Int] = [:]
        for file in SourceScan.files() {
            let count = Self.publicCount(in: try SourceScan.text(of: file))
            if count > 0 { found[file] = count }
        }
        for (file, count) in found.sorted(by: { $0.key < $1.key }) {
            #expect(
                Self.reviewed[file]?.count == count,
                "\(file) logs \(count) values with privacy: .public; logs keep private data redacted (ADR 0012 D66), so review each in LogPrivacyTests"
            )
        }
        for file in Self.reviewed.keys where found[file] == nil {
            Issue.record("\(file) logs nothing public now; remove it from LogPrivacyTests")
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
