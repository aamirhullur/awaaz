import AVFAudio
import AwaazAudio
import AwaazSpeech
import Foundation
import Synchronization

// ADR 0013 D327
nonisolated enum MeetingFixture {
    static let flag = "--e2e-meeting"
    // ADR 0013 D340
    static let unheardFlag = "--e2e-meeting-unheard"
    static let bundleID = "com.example.parley"
    static let appName = "Parley"
    static let theirLines = [
        "Offline mode ships for every plan on Monday.",
        "Pricing stays the same for every team.",
        "Support gets the new help page first.",
        "The release notes go out on Tuesday.",
        "Shortcuts get one line at the end.",
        "Can you send the draft before lunch?",
    ]
    static let yourLines = [
        "Then the email leads with it.",
        "I will draft it tonight.",
        "Good, I will tell support today.",
        "Send me the notes when they land.",
        "That works for me.",
        "Sure, before noon.",
    ]
    static let every: Duration = .seconds(3)
    static let process = AudioProcess(
        object: 0, pid: 0, bundleID: bundleID, app: bundleID, isPlaying: false, isRecording: true)

    static var enabled: Bool {
        E2EMode.isActive && CommandLine.arguments.contains(flag)
    }

    static var unheard: Bool {
        enabled && CommandLine.arguments.contains(unheardFlag)
    }

    // ADR 0013 D340
    static func openedLog(in root: URL) -> URL {
        root.appending(path: "opened.txt")
    }

    static func open(_ url: URL, in root: URL) {
        let log = openedLog(in: root)
        let earlier = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        try? Data((earlier + url.absoluteString + "\n").utf8).write(to: log, options: .atomic)
    }

    struct Input: InputUseWatching {
        func changes() -> AsyncStream<Set<String>> {
            AsyncStream { $0.yield([bundleID]) }
        }
    }

    final class Audio: TrackCapturing {
        private let open = Mutex<AsyncStream<CapturedBuffer>.Continuation?>(nil)
        private let loudness: Float

        init(loudness: Float) {
            self.loudness = loudness
        }

        func start() async throws -> AsyncStream<CapturedBuffer> {
            let (stream, sink) = AsyncStream<CapturedBuffer>.makeStream()
            open.withLock { $0 = sink }
            let talking = Task { [loudness] in
                let said =
                    ToneCapture.tone(seconds: 0.5, amplitude: 0)
                    + ToneCapture.tone(seconds: 1.5, amplitude: loudness)
                    + ToneCapture.tone(seconds: 1, amplitude: 0)
                while !Task.isCancelled {
                    let began = mach_absolute_time()
                    do { try await Task.sleep(for: every) } catch { return }
                    for (index, captured) in said.enumerated() {
                        let time = began + AVAudioTime.hostTime(forSeconds: Double(index) / 10)
                        sink.yield(
                            CapturedBuffer(
                                buffer: captured.buffer, time: AVAudioTime(hostTime: time),
                                level: captured.level))
                    }
                }
            }
            sink.onTermination = { _ in talking.cancel() }
            return stream
        }

        func stop() async {
            open.withLock {
                $0?.finish()
                $0 = nil
            }
        }
    }

    final class Speech: PieceHearing {
        private let said = Mutex<(theirs: Int, yours: Int)>((0, 0))

        func hear(piece samples: [Float]) async throws -> HeardPiece {
            let theirs = (samples.map(abs).max() ?? 0) >= 0.25
            let text = said.withLock { said in
                if theirs {
                    defer { said.theirs += 1 }
                    return theirLines[said.theirs % theirLines.count]
                }
                defer { said.yours += 1 }
                return yourLines[said.yours % yourLines.count]
            }
            let words = text.split(separator: " ").enumerated().map { index, word in
                HeardPiece.Word(
                    text: String(word), start: Double(index) / 12, end: Double(index + 1) / 12,
                    confidence: 1)
            }
            return HeardPiece(words: words)
        }

        func piecesReady() async -> Bool { true }
    }
}
