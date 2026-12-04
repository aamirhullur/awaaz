import AwaazSpeakers
import AwaazStore
import Foundation
import os

extension MeetingCoordinator {
    // ADR 0016 D16
    @concurrent
    nonisolated static func completeSorting(
        of meeting: UUID, with sorting: SpeakerSorting?, in store: TakeStore,
        completion: MeetingSortingCompletion
    ) async {
        let logger = Logger.app
        if let sorting {
            do {
                let lines = try store.meeting(id: meeting)?.lines ?? []
                let assignment = SpeakerAssignment(lines, by: sorting)
                try store.completeSpeakerSorting(
                    of: meeting, speakers: assignment.speakers, lines: assignment.lines,
                    completion: completion)
                logger.notice(
                    "meeting \(meeting, privacy: .public) sorted into \(assignment.speakers.count, privacy: .public) speakers"
                )
                return
            } catch is CancellationError {
                return
            } catch {
                logger.error(
                    "meeting \(meeting, privacy: .public) speaker assignments not stored: \(error)")
            }
        }
        do {
            try store.completeUnsortedMeeting(meeting, completion: completion)
        } catch is CancellationError {
            return
        } catch {
            logger.error("meeting \(meeting, privacy: .public) ready not stored: \(error)")
        }
    }
}
