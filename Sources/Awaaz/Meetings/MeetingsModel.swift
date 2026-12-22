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
    }

    static let limit = 200

    var store: TakeStore? {
        didSet { reload() }
    }
    private(set) var rows: [MeetingListRow] = [] {
        didSet { sections = Self.sections(of: rows, calendar: calendar, today: AppClock.now) }
    }
    private(set) var sections: [MeetingSection] = []
    // ADR 0011 D415
    private(set) var revision = 0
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

    var hasMeetings: Bool {
        !rows.isEmpty
    }

    var isSearching: Bool {
        !query.trimmingCharacters(in: .whitespaces).isEmpty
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

    func reload() {
        defer { revision += 1 }
        guard let store else {
            rows = []
            hasOlder = false
            conversation = nil
            found = []
            suggestions = [:]
            suggesting?.cancel()
            suggesting = nil
            return
        }
        do {
            let summaries = try store.meetings(limit: shown + 1)
            hasOlder = summaries.count > shown
            let rows = summaries.prefix(shown).map(MeetingListRow.init)
            if rows != self.rows {
                self.rows = rows
            }
            try readOpen(from: store)
            error = nil
        } catch {
            fail("Meetings could not be read", error)
        }
    }

    // ADR 0011 D415
    private func reloadNewest() {
        guard let store, let known = rows.first, known.isRecording else { return reload() }
        do {
            guard let row = try store.meetings(limit: 1).first.map(MeetingListRow.init),
                row.id == known.id, row.isRecording
            else { return reload() }
            if row != known { rows[0] = row }
            if openID == row.id { try readOpen(from: store) }
            revision += 1
            error = nil
        } catch {
            fail("Meetings could not be read", error)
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
        suggestions = [:]
        suggesting?.cancel()
        suggesting = nil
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
            Progress(
                phase: meetings.phase, lines: meetings.linesStored,
                speakers: meetings.speakersKept)
        }
        var last: Progress?
        for await progress in changes where progress != last {
            // ADR 0011 D415
            let isOnlyTalk = last?.phase == progress.phase && last?.speakers == progress.speakers
            last = progress
            if isOnlyTalk { reloadNewest() } else { reload() }
        }
    }

    private func dayChanged() {
        sections = Self.sections(of: rows, calendar: calendar, today: AppClock.now)
    }

    // ADR 0011 D361
    private func readOpen(from store: TakeStore) throws {
        guard let openID else { return }
        guard let transcript = try store.meeting(id: openID) else {
            close()
            return
        }
        let shown = self.conversation.flatMap {
            $0.transcript.meeting.id == openID ? $0.starts : nil
        }
        let conversation = MeetingConversation(transcript, keeping: shown ?? [])
        if conversation != self.conversation {
            self.conversation = conversation
            found = conversation.found(query)
            suggest(for: conversation, from: store)
        }
    }

    // ADR 0011 D402
    private func suggest(for conversation: MeetingConversation, from store: TakeStore) {
        suggesting?.cancel()
        suggesting = nil
        guard isOpenSettled else {
            suggestions = [:]
            return
        }
        // ADR 0011 D415
        let said = SuggestedName.names(for: conversation, voiceprints: nil)
        let judged = conversation.transcript.speakers.filter(SuggestedName.isJudged).map(\.id)
        guard !judged.isEmpty else {
            suggestions = said
            return
        }
        let held = conversation.transcript.speakers.compactMap(\.name)
        let kept = suggestions.filter {
            judged.contains($0.key) && $0.value.isFree(beside: held)
        }
        suggestions = kept.merging(said) { _, said in said }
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
