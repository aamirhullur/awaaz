import AwaazCore
import AwaazMeetings
import EventKit
import Foundation
import Synchronization
import os

// ADR 0017 D29
nonisolated struct SystemCalendar: MeetingCalendar {
    let status: @Sendable () -> CalendarAccess
    let ask: @Sendable () async -> Void
    let read: @Sendable (Date, Date) -> [CalendarEvent]

    static let eventKit = SystemCalendar(
        status: { access(EKEventStore.authorizationStatus(for: .event)) },
        ask: { await request() },
        read: { readNow(from: $0, to: $1) })

    func access() async -> CalendarAccess {
        // ADR 0012 D65
        await Blocking.run { status() }
    }

    func requestAccess() async -> CalendarAccess {
        await ask()
        return await access()
    }

    func events(from start: Date, to end: Date) async -> [CalendarEvent] {
        // ADR 0012 D65
        await Blocking.run { read(start, end) }
    }

    static func access(_ status: EKAuthorizationStatus) -> CalendarAccess {
        switch status {
        case .fullAccess: .granted
        case .notDetermined: .undecided
        case .writeOnly, .denied, .restricted: .denied
        @unknown default: .denied
        }
    }

    private static func request() async {
        // ADR 0012 D65
        let store = await Blocking.run { EKEventStore() }
        do {
            _ = try await store.requestFullAccessToEvents()
        } catch {
            Logger.app.error("calendar access not asked: \(error)")
        }
    }

    // ADR 0017 D54
    private static let shared = Mutex(EKEventStore())

    private static func readNow(from start: Date, to end: Date) -> [CalendarEvent] {
        shared.withLock { store in
            let own = store.defaultCalendarForNewEvents?.calendarIdentifier
            let overlapping = store.predicateForEvents(withStart: start, end: end, calendars: nil)
            return store.events(matching: overlapping).map {
                CalendarEvent($0, defaultCalendar: own)
            }
        }
    }
}

extension CalendarEvent {
    nonisolated init(_ event: EKEvent, defaultCalendar: String?) {
        let invited = event.attendees ?? []
        let organizer = event.organizer.flatMap { organizer in
            invited.contains { $0.url == organizer.url } ? nil : organizer
        }
        self.init(
            title: event.title ?? "", start: event.startDate ?? .distantPast,
            end: event.endDate ?? .distantPast,
            origin: Origin(event.calendar, defaultCalendar: defaultCalendar),
            isAllDay: event.isAllDay,
            isCanceled: event.status == .canceled, isFree: event.availability == .free,
            location: event.location, url: event.url, notes: event.notes,
            attendees: (invited + [organizer].compactMap(\.self)).map {
                Attendee($0, organizes: $0.url == event.organizer?.url)
            },
            externalID: event.calendarItemExternalIdentifier
        )
    }
}

extension CalendarEvent.Origin {
    // ADR 0017 D26
    nonisolated init(_ calendar: EKCalendar?, defaultCalendar: String?) {
        guard let calendar else {
            self.init(allowsChanges: false)
            return
        }
        self.init(
            isSubscribed: calendar.type == .subscription || calendar.type == .birthday,
            allowsChanges: calendar.allowsContentModifications,
            isDefault: calendar.calendarIdentifier == defaultCalendar,
            isLocal: calendar.type == .local)
    }
}

extension CalendarEvent.Attendee {
    nonisolated init(_ participant: EKParticipant, organizes: Bool) {
        let address = participant.url
        let email =
            address.scheme?.lowercased() == "mailto"
            ? address.absoluteString.dropFirst("mailto:".count).removingPercentEncoding : nil
        let kind: Kind =
            switch participant.participantType {
            case .room, .resource: .room
            case .group: .group
            default: .person
            }
        self.init(
            name: participant.name, email: email, kind: kind, isYou: participant.isCurrentUser,
            response: Response(participant.participantStatus, organizes: organizes))
    }
}

extension CalendarEvent.Attendee.Response {
    // ADR 0017 D26
    nonisolated init(_ status: EKParticipantStatus, organizes: Bool) {
        let answer: Self =
            switch status {
            case .accepted, .completed, .inProcess: .accepted
            case .tentative: .tentative
            case .declined, .delegated: .declined
            case .pending, .unknown: .unanswered
            @unknown default: .unanswered
            }
        self = organizes && answer != .declined ? .accepted : answer
    }
}
