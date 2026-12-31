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
        // ADR 0016 D28
        let speakers: Int
        // ADR 0011 D423
        let title: String?
    }

    // ADR 0011 D424
    nonisolated private struct Shown: Sendable {
        let limit: Int
        let open: UUID?
        let conversation: MeetingConversation?
        let calendar: Calendar
        let today: Date
    }

    // ADR 0011 D424
    nonisolated private struct Page: Sendable {
        let rows: [MeetingListRow]
        let sections: [MeetingSection]
        let hasOlder: Bool
        let conversation: MeetingConversation?
        let isConversationNew: Bool

        init(_ shown: Shown, from store: TakeStore) throws {
            let summaries = try store.meetings(limit: shown.limit + 1)
            hasOlder = summaries.count > shown.limit
            rows = summaries.prefix(shown.limit).map(MeetingListRow.init)
            sections = MeetingsModel.sections(
                of: rows, calendar: shown.calendar, today: shown.today)
            conversation = try shown.open.flatMap {
                try MeetingsModel.conversation($0, keeping: shown.conversation, from: store)
            }
            isConversationNew = conversation != shown.conversation
        }
    }

    static let limit = 200

    var store: TakeStore? {
        didSet { reload() }
    }
    private(set) var rows: [MeetingListRow] = []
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
    // ADR 0011 D402
    private(set) var suggestions: [UUID: SuggestedName] = [:]
    @ObservationIgnored private(set) var suggesting: Task<Void, Never>?
    @ObservationIgnored var announce: @MainActor (String) -> Void = SavedCards.post
    @ObservationIgnored var readVoiceprints: @Sendable (TakeStore) throws -> [Voiceprint] = {
        try $0.voiceprints()
    }
    private(set) var revealed: Int64?
    var scrollRequest: Int64?
    private(set) var error: String?
    @ObservationIgnored private var shown = MeetingsModel.limit
    // ADR 0011 D424
    @ObservationIgnored private var version = 0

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
        if let dayObserver { center.removeObserver(dayObserver) }
    }

    var hasMeetings: Bool { !rows.isEmpty }

    var isSearching: Bool {
        !query.trimmingCharacters(in: .whitespaces).isEmpty
    }

    // ADR 0011 D365
    var canDeleteOpen: Bool { isOpenSettled }

    // ADR 0011 D373
    var canRenameOpen: Bool { isOpenSettled }

    private var isOpenSettled: Bool {
        conversation?.transcript.meeting.state.isSettled == true
    }

    // ADR 0011 D364
    func take(_ store: TakeStore) async {
        let limit = shown + 1
        _ = try? await store.onQueue { try $0.meetings(limit: limit) }
        self.store = store
    }

    func reload() {
        guard let store else {
            version += 1
            rows = []
            sections = []
            hasOlder = false
            dropConversation()
            return
        }
        attempt("Meetings could not be read") {
            show(try Page(asked, from: store), from: store)
        }
    }

    private func dropConversation() {
        conversation = nil
        found = []
        suggestions = [:]
        suggesting?.cancel()
        suggesting = nil
    }

    @discardableResult
    private func attempt(_ what: String, _ work: () throws -> Void) -> Bool {
        do {
            try work()
            error = nil
            return true
        } catch {
            fail(what, error)
            return false
        }
    }

    // ADR 0011 D424
    func refresh() async {
        let shownError = error
        while !Task.isCancelled {
            guard let store else { return reload() }
            let asked = asked
            let version = version
            do {
                let page = try await store.onQueue { try Page(asked, from: $0) }
                guard version == self.version else { continue }
                show(page, from: store)
                if error == shownError { error = nil }
                return
            } catch {
                guard version == self.version else { continue }
                return fail("Meetings could not be read", error)
            }
        }
    }

    private var asked: Shown {
        Shown(
            limit: shown, open: openID, conversation: conversation,
            calendar: calendar, today: AppClock.now)
    }

    private func show(_ page: Page, from store: TakeStore) {
        version += 1
        hasOlder = page.hasOlder
        if page.rows != rows { rows = page.rows }
        if page.sections != sections { sections = page.sections }
        guard openID != nil else { return }
        guard let conversation = page.conversation else { return close() }
        if page.isConversationNew { show(conversation, from: store) }
    }

    func loadOlder() {
        guard hasOlder, rows.count >= shown else { return }
        shown += Self.limit
        Task { [weak self] in await self?.refresh() }
    }

    func open(_ id: UUID) {
        turn(to: id)
        guard let store else { return }
        do {
            guard let conversation = try Self.conversation(id, keeping: nil, from: store) else {
                return reload()
            }
            show(conversation, from: store)
            error = nil
        } catch {
            fail("Meetings could not be read", error)
        }
    }

    private func turn(to id: UUID) {
        version += 1
        query = ""
        revealed = nil
        openID = id
        conversation = nil
    }

    func close() {
        version += 1
        openID = nil
        dropConversation()
        query = ""
        revealed = nil
    }

    // ADR 0011 D366
    func reveal(_ line: Int64) {
        query = ""
        revealed = line
        scrollRequest = conversation?.turn(holding: line)?.id
    }

    var markdown: String? { conversation?.markdown() }

    // ADR 0011 D365
    func deleteOpen(undo: UndoManager?) {
        guard let openID, let removed = delete(openID) else { return }
        registerRestore(of: removed, undo: undo)
    }

    private func registerRestore(of removed: StoredMeeting, undo: UndoManager?) {
        undo?.registerUndo(withTarget: self) { [weak undo] model in
            model.restore(removed, undo: undo)
        }
        undo?.setActionName("Delete Meeting")
    }

    func delete(_ id: UUID) -> StoredMeeting? {
        guard let store else { return nil }
        do {
            guard let stored = try store.storedMeeting(id: id), stored.meeting.state.isSettled
            else { return nil }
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

    private func restore(_ stored: StoredMeeting, undo: UndoManager?) {
        guard let store else { return }
        let restored = attempt("The meeting could not be put back") {
            try store.restore(stored)
        }
        guard restored else {
            // ADR 0011 D365
            Task { registerRestore(of: stored, undo: undo) }
            return
        }
        turn(to: stored.meeting.id)
        reload()
    }

    // ADR 0011 D373
    func rename(_ voice: MeetingConversation.Voice, to name: String, undo: UndoManager?) {
        guard let store, let conversation, canRenameOpen else { return }
        let name = Self.speakerName(name)
        guard !name.isEmpty, name != conversation.name(of: voice) else { return }
        let meeting = conversation.transcript.meeting.id
        let renamed = attempt("The speaker could not be renamed") {
            switch voice {
            case .speaker(let id):
                try store.renameSpeaker(id: id, to: name)
            case .you:
                try store.nameUnsortedLines(
                    of: meeting, track: .you, speaker: conversation.you, to: name)
            case .them:
                try store.nameUnsortedLines(of: meeting, track: .call, to: name)
            }
        }
        guard renamed else { return }
        reload()
        registerUndo(to: SpeakerNames(conversation.transcript), undo: undo)
    }

    // ADR 0011 D402
    func accept(_ speaker: UUID, undo: UndoManager?) {
        guard let name = suggestions[speaker]?.name,
            let was = conversation?.name(of: .speaker(speaker))
        else { return }
        rename(.speaker(speaker), to: name, undo: undo)
        if self.conversation?.name(of: .speaker(speaker)) == name {
            announce("\(was) named \(name)")
        }
    }

    // ADR 0011 D374
    nonisolated static let nameLimit = 80

    nonisolated static func speakerName(_ typed: String) -> String {
        let words = typed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return String(words.prefix(nameLimit)).trimmingCharacters(in: .whitespaces)
    }

    private func put(_ names: SpeakerNames, undo: UndoManager?) {
        guard let store else { return }
        do {
            guard let now = try store.meeting(id: names.meeting) else { return }
            try store.replaceSpeakers(of: names.meeting, with: names.speakers, lines: names.lines)
            error = nil
            if openID != names.meeting { turn(to: names.meeting) }
            reload()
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
        await follow {
            Progress(
                phase: meetings.phase, lines: meetings.linesStored,
                speakers: meetings.speakersKept, title: meetings.eventTitle)
        }
    }

    func follow(_ progress: @escaping @MainActor @Sendable () -> Progress) async {
        let changes = Observations { progress() }
        var last: Progress?
        for await progress in changes where progress != last {
            last = progress
            await refresh()
        }
    }

    private func dayChanged() {
        version += 1
        sections = Self.sections(of: rows, calendar: calendar, today: AppClock.now)
    }

    // ADR 0011 D361
    private nonisolated static func conversation(
        _ id: UUID, keeping shown: MeetingConversation?, from store: TakeStore
    ) throws -> MeetingConversation? {
        try store.meeting(id: id, words: false).map {
            MeetingConversation(
                $0, keeping: shown?.transcript.meeting.id == id ? shown?.starts ?? [] : [])
        }
    }

    private func show(_ conversation: MeetingConversation, from store: TakeStore) {
        self.conversation = conversation
        found = conversation.found(query)
        suggest(for: conversation, from: store)
    }

    // ADR 0011 D402
    private func suggest(for conversation: MeetingConversation, from store: TakeStore) {
        suggesting?.cancel()
        suggesting = nil
        guard isOpenSettled else {
            suggestions = [:]
            return
        }
        // ADR 0011 D422
        guard conversation.transcript.speakers.contains(where: SuggestedName.isJudged) else {
            suggestions = SuggestedName.names(for: conversation, voiceprints: nil)
            return
        }
        suggestions = SuggestedName.stillAsked(suggestions, in: conversation)
        let read = readVoiceprints
        suggesting = Task { [weak self] in
            let names = await Self.names(for: conversation, in: store, read: read)
            guard let names, !Task.isCancelled, let self, self.conversation == conversation
            else { return }
            self.suggestions = names
        }
    }

    // ADR 0012 D75
    private nonisolated static func names(
        for conversation: MeetingConversation, in store: TakeStore,
        read: @escaping @Sendable (TakeStore) throws -> [Voiceprint]
    ) async -> [UUID: SuggestedName]? {
        guard !Task.isCancelled else { return nil }
        do {
            return try await store.onQueue { store in
                SuggestedName.names(for: conversation, voiceprints: try read(store))
            }
        } catch {
            Logger.app.error("voiceprints not read, no judged voice is given a name: \(error)")
            return SuggestedName.names(for: conversation, voiceprints: nil)
        }
    }

    private func fail(_ what: String, _ error: any Error) {
        self.error = "\(what): \(error)"
        Logger.app.error("\(what, privacy: .public): \(error)")
    }

    nonisolated static func sections(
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

nonisolated struct MeetingSection: Identifiable, Equatable {
    let day: Date
    let title: String
    let rows: [MeetingListRow]

    var id: Date { day }
}
