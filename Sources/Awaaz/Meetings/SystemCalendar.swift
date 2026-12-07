import AwaazMeetings
import EventKit
import Foundation
import os

// ADR 0017 D29
nonisolated struct SystemCalendar: MeetingCalendar {
    func access() async -> CalendarAccess {
        await Self.status()
    }

    func requestAccess() async -> CalendarAccess {
        await Self.request()
        return await Self.status()
    }

    func events(from start: Date, to end: Date) async -> [CalendarEvent] {
        await Self.read(from: start, to: end)
    }

    // ADR 0017 D29
    @concurrent
    private static func status() async -> CalendarAccess {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .granted
        case .notDetermined, .writeOnly: .undecided
        case .denied, .restricted: .denied
        @unknown default: .denied
        }
    }

    @concurrent
    private static func request() async {
        do {
            _ = try await EKEventStore().requestFullAccessToEvents()
        } catch {
            Logger.app.error("calendar access not asked: \(error)")
        }
    }

    @concurrent
    private static func read(from start: Date, to end: Date) async -> [CalendarEvent] {
        let store = EKEventStore()
        let own = store.defaultCalendarForNewEvents?.calendarIdentifier
        let overlapping = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return store.events(matching: overlapping).map { CalendarEvent($0, defaultCalendar: own) }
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
            }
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
