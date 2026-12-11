import Foundation
import Testing

// ADR 0003 D183
@Suite(.scan) nonisolated struct CallAudioTests {
    static let callFolders = ["AwaazAudio/", "AwaazMeetings/", "Awaaz/Meetings/"]

    static let writers: [String: SourceScan.Review] = [
        "AwaazAudio/TakeRecorder.swift": .init(
            [
                "let status = ExtAudioFileWrite(handle.file, buffer.frameLength, buffer.audioBufferList)",
                "try write(converted)", "try write(tail)",
                "let status = ExtAudioFileCreateWithURL(url as CFURL, kAudioFileM4AType, &fileFormat, nil, AudioFileFlags.eraseFile.rawValue, &created)",
            ],
            "writes a dictation take's audio, only when the person keeps audio; no call track reaches it"
        ),
        "AwaazAudio/SystemAudioProbe.swift": .init(
            [
                "let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)"
            ],
            "writes a made-up 440 Hz tone at -90 dBFS, never call or meeting audio, for afplay to play while the owner's probe runs, into the folder script/probe-system-audio.sh makes with mktemp and deletes; only the E2E bundle's probe flag reaches it (ADR 0003 D218)"
        ),
    ]

    static let recorderUsers: Set<String> = [
        "AwaazAudio/TakeRecorder.swift", "AwaazAudio/RecordingError.swift",
        "Awaaz/Take/AudioPump.swift", "Awaaz/Tools/Replay.swift",
    ]

    // ADR 0003 D187
    static let mutingTaps: [String: SourceScan.Review] = [
        "AwaazAudio/OtherAudioMuter.swift": .init(
            ["description.muteBehavior = muting ? .muted : .unmuted"],
            "the dictation muter, whose purpose is to mute other audio while a take records (ADR 0003 D187)"
        )
    ]

    static var writer: Regex<AnyRegexOutput> {
        SourceScan.regex(
            #"\bAVAudioFile\s*\(\s*forWriting|\bExtAudioFile(Create\w*|Write\w*)\s*\(|\bFileHandle\s*\(\s*forWriting|\bAVAssetWriter\b|\bAudioFileCreate\w*\s*\(|\bAudioFileWrite\w*\s*\(|\.\s*write\s*\(\s*(to|contentsOf)\s*:|\bcreateFile\s*\(|\bOutputStream\s*\("#
                + "|" + SourceScan.name("write|pwrite|fwrite") + #"\s*\("#
        )
    }
    static var muting: Regex<AnyRegexOutput> {
        SourceScan.regex(#"\bmuteBehavior\s*[=:].*\.\s*muted(WhenTapped)?\b"#)
    }
    static var engine: Regex<AnyRegexOutput> { SourceScan.regex(#"\bAVAudioEngine\b"#) }
    static var recorder: Regex<AnyRegexOutput> { SourceScan.regex(#"\bTakeRecorder\b"#) }

    static func statements(_ pattern: Regex<AnyRegexOutput>, in text: String) -> [String] {
        SourceScan.statements(of: text).filter {
            $0.code.replacing(#/\bfunc\s+\w+/#, with: "func").contains(pattern)
        }.map(\.code)
    }

    @Test func everyWayToWriteAudioIsFound() {
        let code = """
            let file = try AVAudioFile(forWriting: url, settings: settings)
            ExtAudioFileCreateWithURL(url as CFURL, kAudioFileM4AType, &format, nil, 0, &created)
            ExtAudioFileWrite(file, frames, list)
            let handle = try FileHandle(forWritingTo: part)
            try pcm.write(to: url)
            FileManager.default.createFile(atPath: path, contents: pcm)
            handle.write(contentsOf: pcm)
            write(fd, bytes, count)
            func write(_ buffer: AVAudioPCMBuffer) {}
            let input = try AVAudioFile(forReading: url)
            // ExtAudioFileWrite(file, frames, list)
            """
        #expect(Self.statements(Self.writer, in: code).count == 8)
    }

    @Test func aTapThatMutesIsFoundAcrossLines() {
        let code = """
            description.muteBehavior = .unmuted
            description.muteBehavior = muting ? .muted : .unmuted
            description.muteBehavior = .mutedWhenTapped
            description.muteBehavior =
                .muted
            configure(muteBehavior:
                .muted)
            """
        #expect(Self.statements(Self.muting, in: code).count == 4)
    }

    @Test func aNameThatOnlyStartsWithTheEngineIsNotTheEngine() {
        #expect(!"let state = AVAudioEngineState.idle".contains(Self.engine))
        #expect("let engine = AVAudioEngine()".contains(Self.engine))
    }

    static func foundWriters() throws -> [String: [String]] {
        var found: [String: [String]] = [:]
        for file in SourceScan.files() where Self.callFolders.contains(where: file.hasPrefix) {
            let writes = Self.statements(Self.writer, in: try SourceScan.text(of: file))
            if !writes.isEmpty { found[file] = writes }
        }
        return found
    }

    static func foundRecorderUsers() throws -> [String] {
        try SourceScan.files().filter {
            SourceScan.code(try SourceScan.text(of: $0)).contains(Self.recorder)
        }.sorted()
    }

    @Test func noCallOrMeetingAudioIsWrittenToDisk() throws {
        for difference in SourceScan.differences(
            try Self.foundWriters(), Self.writers,
            rule:
                "it writes to disk in a call or meeting folder; call and meeting audio lives only in its streams and pieces (ADR 0003 D183)",
            list: "CallAudioTests.writers")
        {
            Issue.record(Comment(rawValue: difference))
        }
        for file in try Self.foundRecorderUsers() {
            #expect(
                Self.recorderUsers.contains(file),
                "\(file) uses the take recorder, which writes audio to disk; a call never reaches it (ADR 0003 D183; a file that reaches it through a helper of its own is out of this scan's reach)"
            )
        }
    }

    // ADR 0003 D187
    static func foundMutingTaps() throws -> [String: [String]] {
        var found: [String: [String]] = [:]
        for file in SourceScan.files() {
            let taps = Self.statements(Self.muting, in: try SourceScan.text(of: file))
            if !taps.isEmpty { found[file] = taps }
        }
        return found
    }

    @Test func theCallTapNeverMutes() throws {
        for difference in SourceScan.differences(
            try Self.foundMutingTaps(), Self.mutingTaps,
            rule:
                "it sets a tap's muteBehavior to mute; a muting tap silences the call for the person, and only the dictation muter mutes (ADR 0003 D187)",
            list: "CallAudioTests.mutingTaps")
        {
            Issue.record(Comment(rawValue: difference))
        }
    }

    // ADR 0003 D53
    @Test func nothingUsesAVAudioEngine() throws {
        for file in SourceScan.files() {
            for statement in Self.statements(Self.engine, in: try SourceScan.text(of: file)) {
                Issue.record(
                    "\(file): \(statement) uses AVAudioEngine, which binds to the default input and wakes AirPods' microphone (ADR 0003 D53)"
                )
            }
        }
    }
}
