import AwaazCore
import AwaazStore
import Foundation
import Observation
import os

// ADR 0011 D364
@Observable
final class MeetingsModel {
    nonisolated struct Progress: Equatable, Sendable {
        let phase: MeetingCoordinator.Phase
        let lines: Int
    }

    static let limit = 200

    var store: TakeStore? {
        didSet { reload() }
    }
    private(set) var rows: [MeetingListRow] = [] {
        didSet { sections = Self.sections(of: rows, calendar: calendar, today: AppClock.now) }
    }
    private(set) var sections: [MeetingSection] = []
    private(set) var hasOlder = false
    private(set) var openID: UUID?
    private(set) var conversation: MeetingConversation?
    var query = "" {
        didSet {
            guard query != oldValue else { return }
            found = conversation?.found(query) ?? []
            if !query.isEmpty { revealed = nil }
        }
    }
    private(set) var found: [MeetingConversation.Turn] = []
    private(set) var revealed: Int64?
    var scrollRequest: Int64?
    private(set) var error: String?
    @ObservationIgnored private var shown = MeetingsModel.limit
    @ObservationIgnored private(set) var reloadTask: Task<Void, Never>?

    private let calendar = AppClock.calendar
    private let center: NotificationCenter
    @ObservationIgnored private var dayObserver: (any NSObjectProtocol)?

    init(center: NotificationCenter = .default) {
        self.center = center
        dayObserver = center.addObserver(
            forName: .NSCalendarDayChanged, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.dayChanged() }
        }
    }

    isolated deinit {
        reloadTask?.cancel()
        if let dayObserver { center.removeObserver(dayObserver) }
    }

    var hasMeetings: Bool {
        !rows.isEmpty
    }

    var isSearching: Bool {
        !query.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var openRow: MeetingListRow? {
        rows.first { $0.id == openID }
    }

    // ADR 0011 D365
    var canDeleteOpen: Bool {
        isOpenSettled
    }

    // ADR 0011 D373
    var canRenameOpen: Bool {
        isOpenSettled
    }

    private var isOpenSettled: Bool {
        guard let state = conversation?.transcript.meeting.state else { return false }
        return state != .recording && state != .sorting
    }

    // ADR 0011 D367
    func reload() {
        reloadTask?.cancel()
        guard let store else {
            reloadTask = nil
            rows = []
            hasOlder = false
            conversation = nil
            found = []
            return
        }
        let limit = shown
        let selected = openID
        reloadTask = Task { [weak self] in
            do {
                let page = try await store.meetingPage(limit: limit + 1, selected: selected)
                guard let self, !Task.isCancelled else { return }
                hasOlder = page.summaries.count > limit
                let rows = page.summaries.prefix(limit).map(MeetingListRow.init)
                if rows != self.rows { self.rows = rows }
                if openID == selected { readOpen(page.transcript) }
                error = nil
            } catch {
                guard !Task.isCancelled else { return }
                self?.fail("Meetings could not be read", error)
            }
        }
    }

    func loadOlder() {
        guard hasOlder else { return }
        shown += Self.limit
        reload()
    }

    func open(_ id: UUID) {
        query = ""
        revealed = nil
        openID = id
        conversation = nil
        reload()
    }

    func close() {
        openID = nil
        conversation = nil
        query = ""
        found = []
        revealed = nil
    }

    // ADR 0011 D366
    func reveal(_ line: Int64) {
        query = ""
        revealed = line
        scrollRequest = conversation?.turn(holding: line)?.id
    }

    var markdown: String? {
        conversation?.markdown()
    }

    // ADR 0011 D365
    func deleteOpen(undo: UndoManager?) {
        guard let openID, let removed = delete(openID) else { return }
        undo?.registerUndo(withTarget: self) { model in
            model.restore(removed)
        }
        undo?.setActionName("Delete Meeting")
    }

    func delete(_ id: UUID) -> StoredMeeting? {
        guard let store else { return nil }
        do {
            guard let stored = try store.storedMeeting(id: id) else { return nil }
            guard stored.meeting.state != .recording, stored.meeting.state != .sorting else {
                return nil
            }
            try store.deleteMeeting(id: id)
            if openID == id { close() }
            error = nil
            reload()
            return stored
        } catch {
            fail("The meeting could not be deleted", error)
            return nil
        }
    }

    func restore(_ stored: StoredMeeting) {
        guard let store else { return }
        do {
            try store.restore(stored)
            error = nil
        } catch {
            fail("The meeting could not be put back", error)
        }
        open(stored.meeting.id)
    }

    // ADR 0011 D373
    func rename(_ voice: MeetingConversation.Voice, to name: String, undo: UndoManager?) {
        guard let store, let conversation, canRenameOpen else { return }
        let name = Self.speakerName(name)
        guard !name.isEmpty, name != conversation.name(of: voice) else { return }
        let meeting = conversation.transcript.meeting.id
        do {
            switch voice {
            case .speaker(let id):
                try store.renameSpeaker(id: id, to: name)
            case .you:
                try store.nameUnsortedLines(
                    of: meeting, track: .you, speaker: conversation.you, to: name)
            case .them:
                try store.nameUnsortedLines(of: meeting, track: .call, to: name)
            }
            error = nil
        } catch {
            fail("The speaker could not be renamed", error)
            return
        }
        reload()
        registerUndo(to: SpeakerNames(conversation.transcript), undo: undo)
    }

    // ADR 0011 D374
    static let nameLimit = 80

    static func speakerName(_ typed: String) -> String {
        let words = typed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return String(words.prefix(nameLimit)).trimmingCharacters(in: .whitespaces)
    }

    private func put(_ names: SpeakerNames, undo: UndoManager?) {
        guard let store else { return }
        do {
            guard let now = try store.meeting(id: names.meeting) else { return }
            try store.replaceSpeakers(of: names.meeting, with: names.speakers, lines: names.lines)
            error = nil
            if openID == names.meeting {
                reload()
            } else {
                open(names.meeting)
            }
            registerUndo(to: SpeakerNames(now), undo: undo)
        } catch {
            fail("The speaker's name could not be put back", error)
        }
    }

    private func registerUndo(to names: SpeakerNames, undo: UndoManager?) {
        undo?.registerUndo(withTarget: self) { model in
            model.put(names, undo: undo)
        }
        undo?.setActionName("Rename Speaker")
    }

    // ADR 0011 D367
    func follow(_ meetings: MeetingCoordinator) async {
        let changes = Observations {
            Progress(phase: meetings.phase, lines: meetings.linesStored)
        }
        var last: Progress?
        for await progress in changes where progress != last {
            last = progress
            reload()
        }
    }

    private func dayChanged() {
        sections = Self.sections(of: rows, calendar: calendar, today: AppClock.now)
    }

    private func readOpen(_ transcript: MeetingTranscript?) {
        guard openID != nil else { return }
        guard let transcript else {
            close()
            return
        }
        let conversation = MeetingConversation(transcript)
        if conversation != self.conversation {
            self.conversation = conversation
            found = conversation.found(query)
        }
    }

    private func fail(_ what: String, _ error: any Error) {
        self.error = "\(what): \(error)"
        Logger.app.error("\(what, privacy: .public): \(error)")
    }

    static func sections(
        of rows: [MeetingListRow], calendar: Calendar, today: Date
    ) -> [MeetingSection] {
        var days: [(day: Date, rows: [MeetingListRow])] = []
        for row in rows {
            let day = calendar.startOfDay(for: row.startedAt)
            if days.last?.day == day {
                days[days.count - 1].rows.append(row)
            } else {
                days.append((day, [row]))
            }
        }
        return days.map {
            MeetingSection(
                day: $0.day,
                title: HistorySection.title(for: $0.day, today: today, calendar: calendar),
                rows: $0.rows)
        }
    }
}

struct SpeakerNames: Equatable {
    let meeting: UUID
    let speakers: [MeetingSpeakerRecord]
    let lines: [Int64: UUID]

    init(_ transcript: MeetingTranscript) {
        meeting = transcript.meeting.id
        speakers = transcript.speakers
        lines = Dictionary(
            transcript.lines.compactMap { line in line.speakerID.map { (line.id, $0) } },
            uniquingKeysWith: { first, _ in first })
    }
}

struct MeetingSection: Identifiable, Equatable {
    let day: Date
    let title: String
    let rows: [MeetingListRow]

    var id: Date { day }
}
