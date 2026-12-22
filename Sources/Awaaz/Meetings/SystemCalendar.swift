import AwaazCore
import AwaazMeetings
import EventKit
import Foundation
import SwiftUI
import Synchronization
import os

// ADR 0017 D29
nonisolated struct SystemCalendar: MeetingCalendar {
    let status: @Sendable () -> CalendarAccess
    let ask: @Sendable () async -> Void
    let read: @Sendable (Date, Date, Set<String>) -> [CalendarEvent]
    let list: @Sendable () -> [CalendarAccount]
    let watch: @Sendable () -> AsyncStream<Void>

    static let eventKit = SystemCalendar(
        status: { access(EKEventStore.authorizationStatus(for: .event)) },
        ask: { await request() },
        read: { readNow(from: $0, to: $1, off: $2) },
        list: { accountsNow() },
        watch: { StoreWatch.stream() })

    func access() async -> CalendarAccess {
        // ADR 0012 D65
        await Blocking.run { status() }
    }

    func requestAccess() async -> CalendarAccess {
        await ask()
        return await access()
    }

    func events(from start: Date, to end: Date, off: Set<String>) async -> [CalendarEvent] {
        // ADR 0012 D65
        await Blocking.run { read(start, end, off) }
    }

    func accounts() async -> [CalendarAccount] {
        // ADR 0012 D65
        await Blocking.run { list() }
    }

    func changes() -> AsyncStream<Void> { watch() }

    static func access(_ status: EKAuthorizationStatus) -> CalendarAccess {
        switch status {
        case .fullAccess: .granted
        case .notDetermined: .undecided
        case .writeOnly: .addOnly
        case .denied, .restricted: .denied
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

    private static func readNow(
        from start: Date, to end: Date, off: Set<String>
    ) -> [CalendarEvent] {
        let store = EKEventStore()
        // ADR 0017 D60
        let on: [EKCalendar]? =
            off.isEmpty
            ? nil
            : store.calendars(for: .event).filter { !off.contains($0.calendarIdentifier) }
        if let on, on.isEmpty { return [] }
        let own = store.defaultCalendarForNewEvents?.calendarIdentifier
        let overlapping = store.predicateForEvents(withStart: start, end: end, calendars: on)
        return store.events(matching: overlapping).map { CalendarEvent($0, defaultCalendar: own) }
    }

    // ADR 0017 D60
    private static func accountsNow() -> [CalendarAccount] {
        let store = EKEventStore()
        let naming = store.calendars(for: .event).filter {
            CalendarEvent.Origin($0, defaultCalendar: nil).canNameCalls
        }
        let accounts = store.sources.map { source in
            CalendarAccount(
                id: source.sourceIdentifier, type: source.sourceType, title: source.title,
                calendars: naming.filter { $0.source?.sourceIdentifier == source.sourceIdentifier }
                    .map { calendar in
                        CalendarAccount.Listed(
                            id: calendar.calendarIdentifier, name: calendar.title,
                            cgColor: calendar.cgColor)
                    }
                    .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending })
        }
        return CalendarAccount.inOrder(accounts.filter { !$0.calendars.isEmpty })
    }
}

// ADR 0017 D63
private nonisolated final class StoreWatch: Sendable {
    private let store = Mutex<EKEventStore?>(nil)
    private let token: NotificationCenter.ObservationToken

    private init(_ change: AsyncStream<Void>.Continuation) {
        token = NotificationCenter.default.addObserver(
            of: EKEventStore.self, for: .changed
        ) { _ in
            change.yield()
        }
    }

    static func stream() -> AsyncStream<Void> {
        let (changes, change) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let watch = StoreWatch(change)
        change.onTermination = { _ in withExtendedLifetime(watch) {} }
        Task {
            // ADR 0012 D65
            await Blocking.run { watch.connect() }
            change.yield()
        }
        return changes
    }

    private func connect() {
        store.withLock { store in
            store = EKEventStore()
            _ = store?.sources
        }
    }
}

extension CalendarAccount {
    // ADR 0017 D60
    nonisolated init(id: String, type: EKSourceType, title: String, calendars: [Listed]) {
        let kind = Kind(type, title: title)
        self.init(
            id: id, name: kind == .onMyMac ? "On My Mac" : title, kind: kind, calendars: calendars)
    }
}

extension CalendarAccount.Listed {
    // ADR 0017 D60
    nonisolated init(id: String, name: String, cgColor: CGColor?) {
        self.init(id: id, name: name, color: cgColor.map { Color(cgColor: $0) } ?? .gray)
    }
}

extension CalendarAccount.Kind {
    // ADR 0017 D66
    nonisolated init(_ type: EKSourceType, title: String) {
        self =
            switch type {
            case .local: .onMyMac
            case .mobileMe: .iCloud
            case .calDAV where title == "iCloud": .iCloud
            default: .other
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
            attendees: Attendee.inOrder(
                (invited + [organizer].compactMap(\.self)).map {
                    Attendee($0, organizes: $0.url == event.organizer?.url)
                }),
            externalID: event.calendarItemExternalIdentifier,
            calendarID: event.calendar?.calendarIdentifier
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
            case .person: .person
            case .room, .resource: .room
            case .group: .group
            // ADR 0017 D55
            default: .unknown
            }
        self.init(
            name: participant.name, email: email, kind: kind, isYou: participant.isCurrentUser,
            response: Response(participant.participantStatus, organizes: organizes))
    }

    // ADR 0017 D61
    nonisolated static func inOrder(_ guests: [Self]) -> [Self] {
        guests.sorted { one, other in
            let names = (one.name ?? one.email ?? "").localizedStandardCompare(
                other.name ?? other.email ?? "")
            guard names == .orderedSame else { return names == .orderedAscending }
            return (one.email ?? "") < (other.email ?? "")
        }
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
