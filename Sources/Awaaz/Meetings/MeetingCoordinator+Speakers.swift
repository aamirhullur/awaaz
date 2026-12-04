import AwaazSpeakers
import AwaazStore
import Foundation
import os

extension MeetingCoordinator {
    // ADR 0016 D17
    func sortSpeakers(of meeting: UUID, with voices: any VoiceSorting, in store: TakeStore) async {
        let logger = Logger.app
        let began = ContinuousClock.now
        do {
            let sorting = try await voices.finish()
            let assignment = try await Self.assign(meeting, by: sorting, in: store)
            logger.notice(
                "meeting \(meeting, privacy: .public) sorted into \(assignment.speakers.count, privacy: .public) speakers in \((ContinuousClock.now - began).milliseconds, privacy: .public) ms"
            )
        } catch {
            logger.error(
                "meeting \(meeting, privacy: .public) speakers not sorted, its call lines stay unsorted: \(error)"
            )
        }
    }

    @concurrent
    private nonisolated static func assign(
        _ meeting: UUID, by sorting: SpeakerSorting, in store: TakeStore
    ) async throws -> SpeakerAssignment {
        let lines = try store.meeting(id: meeting)?.lines ?? []
        let assignment = SpeakerAssignment(lines, by: sorting)
        try store.replaceSpeakers(of: meeting, with: assignment.speakers, lines: assignment.lines)
        return assignment
    }

    @concurrent
    nonisolated static func ready(_ meeting: UUID, in store: TakeStore) async throws {
        try store.setMeetingState(id: meeting, to: .ready)
    }
}
