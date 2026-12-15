import AwaazMeetings
import AwaazSpeakers
import AwaazStore
import Foundation
import os

extension MeetingCoordinator {
    // ADR 0016 D16
    @concurrent
    nonisolated static func completeSorting(
        of meeting: UUID, with sorting: SpeakerSorting?, marks: MeetMarks? = nil,
        invited: String? = nil, in store: TakeStore
    ) async {
        let logger = Logger.app
        // ADR 0017 D55
        if sorting != nil || marks?.isEmpty == false || invited != nil {
            do {
                let readsVoiceprints = sorting != nil
                // ADR 0012 D75
                let (lines, speakers, prints) = try await store.onQueue { store in
                    let stored = try store.meeting(id: meeting)
                    return (
                        stored?.lines ?? [], stored?.speakers ?? [],
                        readsVoiceprints ? Self.voiceprints(in: store) : []
                    )
                }
                // ADR 0016 D18
                let assignment =
                    sorting == nil
                    ? SpeakerAssignment(
                        lines, keeping: speakers, marks: marks, invited: invited)
                    : SpeakerAssignment(
                        lines, by: sorting, marks: marks, invited: invited, voiceprints: prints)
                try await store.onQueue { [assignment] store in
                    try store.completeSpeakerSorting(
                        of: meeting, speakers: assignment.speakers, lines: assignment.lines)
                }
                let named = { (source: MeetingSpeakerRecord.NameSource) in
                    assignment.speakers.filter { $0.nameSource == source }.count
                }
                // ADR 0017 D44
                logger.notice(
                    "meeting \(meeting, privacy: .public) sorted into \(assignment.speakers.count, privacy: .public) speakers, \(named(.meet), privacy: .public) named by Meet, \(named(.calendar), privacy: .public) by the calendar and \(named(.voiceprint), privacy: .public) by voiceprint"
                )
                return
            } catch {
                logger.error(
                    "meeting \(meeting, privacy: .public) speaker assignments not stored: \(error)")
            }
        }
        do {
            // ADR 0012 D75
            try await store.onQueue { store in try store.completeUnsortedMeeting(meeting) }
        } catch {
            logger.error("meeting \(meeting, privacy: .public) ready not stored: \(error)")
        }
    }

    // ADR 0016 D26
    nonisolated static func liveVoiceprints(in store: TakeStore) async -> [Voiceprint] {
        // ADR 0012 D75
        (try? await store.onQueue { store in Self.voiceprints(in: store) }) ?? []
    }

    // ADR 0007 D114
    private nonisolated static func voiceprints(in store: TakeStore) -> [Voiceprint] {
        do {
            return try store.voiceprints()
        } catch {
            Logger.app.error("voiceprints not read, no voice is named by one: \(error)")
            return []
        }
    }

    // ADR 0017 D44
    @concurrent
    nonisolated static func keep(
        _ meet: MeetSignals, _ marks: MeetMarks, of meeting: UUID, in store: TakeStore
    ) async {
        let names = meet.everyone.filter { $0 != MeetingConversation.you }.map {
            MeetingName(name: $0, source: .meet)
        }
        let spoken = marks.marks.map {
            SpeakingMark(name: $0.name, start: $0.start, end: $0.end)
        }
        do {
            // ADR 0012 D75
            try await store.onQueue { store in
                try store.addMeetingNames(names, to: meeting)
                try store.addSpeakingMarks(spoken, to: meeting)
            }
        } catch {
            Logger.app.error("meeting \(meeting, privacy: .public) Meet names not stored: \(error)")
        }
    }
}
