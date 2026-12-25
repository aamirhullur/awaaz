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

    static var engine: Regex<AnyRegexOutput> { SourceScan.regex(#"\bAVAudioEngine\b"#) }

    static func statements(_ pattern: Regex<AnyRegexOutput>, in text: String) -> [String] {
        SourceScan.statements(of: text).filter {
            $0.code.replacing(#/\bfunc\s+\w+/#, with: "func").contains(pattern)
        }.map(\.code)
    }

    @Test func aNameThatOnlyStartsWithTheEngineIsNotTheEngine() {
        #expect(!"let state = AVAudioEngineState.idle".contains(Self.engine))
        #expect("let engine = AVAudioEngine()".contains(Self.engine))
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
