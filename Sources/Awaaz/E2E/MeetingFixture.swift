import AVFAudio
import AVFoundation
import AppKit
import AwaazAudio
import AwaazCore
import AwaazMeetings
import AwaazSpeech
import Foundation
import SwiftUI
import Synchronization

// ADR 0013 D327
nonisolated enum MeetingFixture {
    static let flag = "--e2e-meeting"
    // ADR 0013 D401
    static let unheardFlag = "--e2e-meeting-unheard"
    static let bundleID = "com.example.parley"
    static let appName = "Parley"
    static let theirLines = [
        "Offline mode ships for every plan on Monday.",
        "Pricing stays the same for every team.",
        "Support gets the new help page first, before the release notes go out on Tuesday, "
            + "and the email leads with offline mode and says it twice so nobody misses it.",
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
    @MainActor static var callParts: CallWatcher.Parts {
        var parts = CallWatcher.Parts()
        parts.inputUse = Input()
        parts.open = { [CallApp.OpenApp(pid: 0, bundleID: bundleID, policy: .regular)] }
        parts.name = { _ in appName }
        // ADR 0013 D358
        let asks = isBrowser
        parts.isBrowser = { _, _ in asks }
        parts.site = { _ in asks ? askHost : nil }
        return parts
    }

    static let askFlag = "--e2e-ask-call"
    static var isBrowser: Bool { CommandLine.arguments.contains(askFlag) }
    static let askHost = "meet.google.com"

    static var enabled: Bool {
        E2EMode.isActive && CommandLine.arguments.contains(flag)
    }

    static var unheard: Bool {
        enabled && CommandLine.arguments.contains(unheardFlag)
    }

    // ADR 0011 D398
    static let frontFlag = "--e2e-front-app"
    static let frontBundleID = "com.example.northwind"
    static let frontName = "Northwind Conference Room Display"
    // ADR 0011 D398
    static let wideFrontFlag = "--e2e-front-app-wide"
    static let wideFrontName = String(repeating: "MW", count: 12)

    @MainActor static var frontParts: FrontCallApp.Parts {
        var parts = FrontCallApp.Parts.quiet
        let wide = CommandLine.arguments.contains(wideFrontFlag)
        guard wide || CommandLine.arguments.contains(frontFlag) else { return parts }
        let name = wide ? wideFrontName : frontName
        parts.front = { FrontCallApp.Front(pid: 1, bundleID: frontBundleID, name: name) }
        parts.isBrowser = { _, _ in true }
        return parts
    }

    // ADR 0011 D398
    static let refusedFlag = "--e2e-microphone-refused"

    static var refused: Bool {
        enabled && CommandLine.arguments.contains(refusedFlag)
    }

    struct Refused: TrackCapturing {
        func start() async throws -> AsyncStream<CapturedBuffer> {
            throw CaptureError.microphoneNotAuthorized(.denied)
        }

        func stop() async {}
    }

    // ADR 0013 D401
    static func openedLog(in root: URL) -> URL {
        root.appending(path: "opened.txt")
    }

    static func open(_ url: URL, in root: URL) {
        let log = openedLog(in: root)
        let earlier = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        try? Data((earlier + url.absoluteString + "\n").utf8).write(to: log, options: .atomic)
    }

    // ADR 0013 D340
    static let calendarFlag = "--e2e-calendar"
    static let eventTitle = "Kestrel weekly sync"
    static let calendarID = "work"
    static let invited = [
        CalendarEvent.Attendee(
            name: "Mira Castellanos", email: "mira.castellanos@kestrel.example", isYou: true),
        CalendarEvent.Attendee(name: nil, email: "jonah.abernathy@kestrel.example"),
        CalendarEvent.Attendee(name: "Ines Okafor", email: "ines@orbitlabs.example"),
        CalendarEvent.Attendee(
            name: "Studio 4B", email: "studio4b@rooms.kestrel.example", kind: .room),
    ]

    static func calendar(arguments: [String] = CommandLine.arguments) -> Schedule {
        let named = arguments.firstIndex(of: calendarFlag).flatMap { index in
            arguments.indices.contains(index + 1) ? arguments[index + 1] : nil
        }
        let access: CalendarAccess =
            switch named {
            case "undecided": .undecided
            case "granted": .granted
            default: .denied
            }
        return Schedule(access: access)
    }

    final class Schedule: MeetingCalendar {
        private let granted: Mutex<CalendarAccess>

        init(access: CalendarAccess) {
            granted = Mutex(access)
        }

        func access() async -> CalendarAccess { granted.withLock { $0 } }

        func requestAccess() async -> CalendarAccess {
            granted.withLock { access in
                if access == .undecided { access = .granted }
                return access
            }
        }

        // ADR 0017 D60
        func accounts() async -> [CalendarAccount] {
            guard granted.withLock({ $0 }) == .granted else { return [] }
            if let size = BenchControl.calendarSize {
                return [
                    CalendarAccount(
                        id: "kestrel", name: "Kestrel", kind: .other,
                        calendars: (0..<size.calendars).map {
                            .init(id: "cal\($0)", name: "Calendar \($0)", color: .blue)
                        })
                ]
            }
            return [
                CalendarAccount(
                    id: "kestrel", name: "Kestrel", kind: .other,
                    calendars: [.init(id: calendarID, name: "Work", color: .blue)])
            ]
        }

        // ADR 0017 D63
        func changes() -> AsyncStream<Void> {
            AsyncStream { changes in
                changes.yield()
                changes.finish()
            }
        }

        func events(from start: Date, to end: Date, off: Set<String>) async -> [CalendarEvent] {
            guard granted.withLock({ $0 }) == .granted, !off.contains(calendarID) else {
                return []
            }
            if let size = BenchControl.calendarSize {
                return (0..<size.events).map { index in
                    let begins = start.addingTimeInterval(
                        Double(index) * 8 * 86_400 / Double(size.events))
                    return CalendarEvent(
                        title: "Sync \(index)", start: begins, end: begins.addingTimeInterval(1800),
                        origin: .own, attendees: invited,
                        calendarID: "cal\(index % size.calendars)")
                }
            }
            return [
                CalendarEvent(
                    title: "Offsite", start: start.addingTimeInterval(-3600),
                    end: start.addingTimeInterval(36_000), origin: .own, isAllDay: true,
                    attendees: invited, calendarID: calendarID),
                CalendarEvent(
                    title: eventTitle, start: start.addingTimeInterval(-120),
                    end: start.addingTimeInterval(1680), origin: .own, attendees: invited,
                    calendarID: calendarID),
            ]
        }
    }

    struct Input: InputUseWatching {
        func changes() -> AsyncStream<AudioUse> {
            AsyncStream { $0.yield(AudioUse(recording: [bundleID])) }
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
            let parts = text.split(separator: " ")
            let said = Self.lastSaid(in: samples)
            let start = Double(said.lowerBound) / 16_000
            let step = Double(said.count) / 16_000 / Double(max(parts.count, 1))
            let words = parts.enumerated().map { index, word in
                HeardPiece.Word(
                    text: String(word), start: start + Double(index) * step,
                    end: start + Double(index + 1) * step, confidence: 1)
            }
            return HeardPiece(words: words)
        }

        static func lastSaid(in samples: [Float]) -> Range<Int> {
            guard let last = samples.lastIndex(where: { $0.magnitude > 0.001 }) else {
                return 0..<samples.count
            }
            var first = last
            var index = last
            while index > 0, first - index <= 4_800 {
                index -= 1
                if samples[index].magnitude > 0.001 { first = index }
            }
            return first..<(last + 1)
        }

        func piecesReady() async -> Bool { true }
    }
}
