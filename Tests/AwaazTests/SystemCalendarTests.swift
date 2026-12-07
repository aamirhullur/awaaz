import AwaazMeetings
import EventKit
import Testing

@testable import Awaaz

// ADR 0017 D26
@Suite struct SystemCalendarTests {
    typealias Response = CalendarEvent.Attendee.Response

    @Test(
        arguments: [
            (EKParticipantStatus.accepted, false, Response.accepted),
            (.tentative, false, .tentative),
            (.pending, false, .unanswered),
            (.unknown, false, .unanswered),
            (.declined, false, .declined),
            (.delegated, false, .declined),
            (.completed, false, .accepted),
            (.inProcess, false, .accepted),
            (.unknown, true, .accepted),
            (.pending, true, .accepted),
            (.tentative, true, .accepted),
            (.declined, true, .declined),
        ] as [(EKParticipantStatus, Bool, Response)])
    func anInviteesAnswerIsReadFromTheirStatus(
        status: EKParticipantStatus, organizes: Bool, answer: Response
    ) {
        #expect(Response(status, organizes: organizes) == answer)
    }
}
