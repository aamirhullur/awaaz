import AwaazStore
import Foundation

nonisolated struct MeetingListRow: Identifiable, Equatable {
    let id: UUID
    let startedAt: Date
    // ADR 0011 D423
    let title: String?
    let appName: String
    let appBundleID: String?
    let state: MeetingRecord.State
    let duration: TimeInterval
    let lineCount: Int
    let people: [String]
    let preview: String?

    init(_ summary: MeetingSummary) {
        let meeting = summary.meeting
        id = meeting.id
        startedAt = meeting.startedAt
        title = meeting.title
        appName = meeting.appName ?? "Call"
        appBundleID = meeting.appBundleID
        state = meeting.state
        duration = summary.duration
        lineCount = summary.lineCount
        people = Self.people(summary.speakers, you: summary.you)
        preview = meeting.state == .recording ? summary.lastLine : summary.firstLine
    }

    var isRecording: Bool {
        state == .recording
    }

    var time: String {
        startedAt.formatted(date: .omitted, time: .shortened)
    }

    var durationLabel: String {
        Self.durationLabel(duration)
    }

    var emptyLine: String {
        Self.emptyLine(recording: isRecording)
    }

    static func emptyLine(recording: Bool) -> String {
        recording ? "Listening for the first line." : "Nothing was heard."
    }

    static func people(_ speakers: [MeetingSpeakerRecord], you: UUID?) -> [String] {
        speakers.filter { $0.nameSource != .you && $0.id != you }.map(MeetingConversation.name)
    }

    static func title(of meeting: MeetingRecord) -> String {
        // ADR 0017 D50
        meeting.title ?? meeting.appName.map { "\($0) call" } ?? "Meeting"
    }

    static func durationLabel(_ duration: TimeInterval) -> String {
        let seconds = max(Int(duration.rounded()), 0)
        guard seconds >= 60 else { return "\(seconds) s" }
        let minutes = seconds / 60
        guard minutes >= 60 else { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
    }

    static func note(
        for state: MeetingRecord.State, ending: MeetingRecord.Ending? = nil,
        after duration: TimeInterval
    ) -> String? {
        // ADR 0017 D53
        if state == .ready, ending == .quiet {
            return "Recording stopped on its own after 15 minutes with no speech."
        }
        return switch state {
        case .interrupted where duration < 1: "awaaz stopped before a line was heard."
        case .interrupted:
            "awaaz stopped \(durationLabel(duration)) in. The lines before that are kept."
        case .sorting: "Sorting out who said what."
        case .recording, .ready: nil
        }
    }
}
