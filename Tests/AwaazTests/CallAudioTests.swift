import Foundation
import Testing

// ADR 0003 D183
@Suite nonisolated struct CallAudioTests {
    static let callFolders = ["AwaazAudio/", "AwaazMeetings/", "Awaaz/Meetings/"]

    static let writers: [String: (count: Int, why: String)] = [
        "AwaazAudio/TakeRecorder.swift": (
            2,
            "writes a dictation take's audio, only when the person keeps audio; no call track reaches it"
        )
    ]

    static let recorderUsers: Set<String> = [
        "AwaazAudio/TakeRecorder.swift", "AwaazAudio/RecordingError.swift",
        "Awaaz/Take/AudioPump.swift", "Awaaz/Tools/Replay.swift",
    ]

    static var writer: Regex<AnyRegexOutput> {
        try! Regex(
            #"AVAudioFile\s*\(\s*forWriting|ExtAudioFile(Create\w*|Write\w*)\s*\(|FileHandle\s*\(\s*forWriting|AVAssetWriter|AudioFileCreate\w*\s*\(|AudioFileWrite\w*\s*\("#
        )
    }
    static var muting: Regex<AnyRegexOutput> {
        SourceScan.regex(#"muteBehavior\s*=.*\.muted(WhenTapped)?\b"#)
    }

    static func count(_ pattern: Regex<AnyRegexOutput>, in text: String) -> Int {
        SourceScan.code(text).matches(of: pattern).count
    }

    @Test func everyWayToWriteAudioIsFound() {
        let code = """
            let file = try AVAudioFile(forWriting: url, settings: settings)
            ExtAudioFileCreateWithURL(url as CFURL, kAudioFileM4AType, &format, nil, 0, &created)
            ExtAudioFileWrite(file, frames, list)
            let handle = try FileHandle(forWritingTo: part)
            let input = try AVAudioFile(forReading: url)
            // ExtAudioFileWrite(file, frames, list)
            """
        #expect(Self.count(Self.writer, in: code) == 4)
    }

    @Test func aTapThatMutesIsFound() {
        let code = """
            description.muteBehavior = .unmuted
            description.muteBehavior = muting ? .muted : .unmuted
            description.muteBehavior = .mutedWhenTapped
            """
        #expect(Self.count(Self.muting, in: code) == 2)
    }

    @Test func noCallOrMeetingAudioIsWrittenToDisk() throws {
        for file in SourceScan.files() where Self.callFolders.contains(where: file.hasPrefix) {
            let count = Self.count(Self.writer, in: try SourceScan.text(of: file))
            #expect(
                count == (Self.writers[file]?.count ?? 0),
                "\(file) has \(count) calls that write audio to disk; call and meeting audio lives only in its streams and pieces (ADR 0003 D183), so review it in CallAudioTests"
            )
        }
        for file in SourceScan.files()
        where SourceScan.code(try SourceScan.text(of: file)).contains("TakeRecorder") {
            #expect(
                Self.recorderUsers.contains(file),
                "\(file) uses the take recorder, which writes audio to disk; a call never reaches it (ADR 0003 D183)"
            )
        }
    }

    // ADR 0003 D187
    @Test func theCallTapNeverMutes() throws {
        for file in SourceScan.files() where file != "AwaazAudio/OtherAudioMuter.swift" {
            let count = Self.count(Self.muting, in: try SourceScan.text(of: file))
            #expect(
                count == 0,
                "\(file) sets a tap's muteBehavior to mute; a muting tap silences the call for the person (ADR 0003 D187); only the dictation muter mutes"
            )
        }
    }

    // ADR 0003 D53
    @Test func nothingUsesAVAudioEngine() throws {
        for file in SourceScan.files() {
            #expect(
                !SourceScan.code(try SourceScan.text(of: file)).contains("AVAudioEngine"),
                "\(file) uses AVAudioEngine, which binds to the default input and wakes AirPods' microphone (ADR 0003 D53)"
            )
        }
    }
}
