import AwaazRemote
import AwaazStore
import Foundation

// ADR 0015 D14
nonisolated enum MeetingReply {
    static func reply(
        to request: MeetingsRequest, from store: TakeStore
    ) throws(TranscribeFailure) -> Reply {
        do {
            switch request {
            case .list(let limit):
                return list(try store.meetings(limit: limit))
            case .show(let reference, let format):
                guard let id = try id(of: reference, in: store),
                    let transcript = try store.meeting(id: id)
                else { throw TranscribeFailure.notFound }
                let marks = format == .lines ? try store.bookmarks(of: id) : []
                return show(transcript, marks: marks, as: format)
            }
        } catch let failure as TranscribeFailure {
            throw failure
        } catch {
            throw .internal
        }
    }

    static func id(of reference: MeetingReference, in store: TakeStore) throws -> UUID? {
        switch reference {
        case .id(let id): id
        case .last: try store.meetings(limit: 1).first?.meeting.id
        }
    }

    static func list(_ summaries: [MeetingSummary]) -> Reply {
        var reply = Reply()
        for summary in summaries {
            reply.append(
                .meeting(
                    info(
                        summary.meeting, duration: summary.duration, lineCount: summary.lineCount,
                        people: MeetingListRow.people(summary.speakers, you: summary.you))))
        }
        return reply
    }

    static func show(
        _ transcript: MeetingTranscript, marks: [TimeInterval], as format: MeetingFormat
    ) -> Reply {
        let conversation = MeetingConversation(transcript)
        var reply = Reply()
        switch format {
        case .markdown:
            reply.append(text: conversation.markdown())
        case .lines:
            let you = transcript.lines.first { $0.track == .you && $0.speakerID != nil }?.speakerID
            reply.append(
                .meeting(
                    info(
                        transcript.meeting, duration: conversation.duration,
                        lineCount: transcript.lines.count,
                        people: MeetingListRow.people(transcript.speakers, you: you), marks: marks))
            )
            for turn in conversation.turns {
                for line in turn.lines {
                    reply.append(
                        .meetingLine(
                            Self.line(line, speaker: turn.speaker, marks: marks)))
                }
            }
        }
        return reply
    }

    static func info(
        _ meeting: MeetingRecord, duration: TimeInterval, lineCount: Int, people: [String],
        marks: [TimeInterval]? = nil
    ) -> MeetingInfo {
        MeetingInfo(
            id: meeting.id, started: meeting.startedAt, ended: meeting.endedAt,
            title: MeetingListRow.title(of: meeting), app: meeting.appName,
            minutes: Int((duration / 60).rounded()), state: state(meeting.state),
            lineCount: lineCount, people: people, marks: marks)
    }

    static func state(_ state: MeetingRecord.State) -> MeetingInfo.State {
        switch state {
        case .recording: .recording
        case .sorting: .sorting
        case .ready: .ready
        case .interrupted: .interrupted
        }
    }

    static func line(
        _ line: MeetingLineRecord, speaker: String, marks: [TimeInterval]
    ) -> MeetingLine {
        MeetingLine(
            start: line.start, end: line.end, track: line.track == .you ? .you : .them,
            speaker: speaker, speakerID: line.speakerID, text: line.text,
            marks: marks.filter { $0 >= line.start && $0 < line.end })
    }
}
