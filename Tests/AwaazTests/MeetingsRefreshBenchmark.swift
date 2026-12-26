import AwaazCore
import AwaazStore
import Darwin
import Foundation
import GRDB
import Observation
import Synchronization
import Testing
import os

@testable import Awaaz
@testable import AwaazStore

@MainActor @Observable final class BenchCounter { var lines = 0 }

@MainActor
@Suite(
    .serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct MeetingsRefreshBenchmark {
    typealias Kit = DatabaseBenchKit

    static func ms(_ since: UInt64) -> Double {
        Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - since) / 1e6
    }

    static func line(_ name: String, _ times: [Double]) {
        let sorted = times.sorted()
        let median = String(format: "%.2f", sorted[sorted.count / 2])
        let worst = String(format: "%.2f", sorted[sorted.count - 1])
        print("BENCH \(name): median \(median) ms, worst \(worst) ms, n=\(sorted.count)")
    }

    static func run(
        _ name: String, _ runs: Int, before: () throws -> Void = {},
        _ body: () async throws -> Void
    ) async throws {
        var wall: [Double] = []
        var cpu: [Double] = []
        for _ in 0..<runs {
            try before()
            let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            let used = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            try await body()
            cpu.append(Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - used) / 1e6)
            wall.append(ms(start))
        }
        line("\(name) | wall", wall)
        line("\(name) | main CPU", cpu)
        var gaps: [Double] = []
        for _ in 0..<runs {
            try before()
            gaps.append(try await gap(body))
        }
        line("\(name) | main held", gaps)
    }

    static func gap(_ body: () async throws -> Void) async throws -> Double {
        var worst = 0.0
        var last = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        let ticking = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .microseconds(500))
                worst = max(worst, ms(last))
                last = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            }
        }
        try await Task.sleep(for: .milliseconds(5))
        worst = 0
        last = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        try await body()
        worst = max(worst, ms(last))
        ticking.cancel()
        await ticking.value
        return worst
    }

    @Test(arguments: [500, 3_000]) func meetings(count: Int) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-bench-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try TakeStore(directory: folder, custody: InMemoryKeyCustody())
        defer { try? store.close() }
        let ids = try Kit.seedMeetings(count, lines: 600, into: store, now: AppClock.now)
        let live = ids[0]
        let tag = "meetings=\(count)"
        print("BENCH \(tag) file \(Kit.megabytes(of: folder)) MB")

        try await Self.run("\(tag) first list OLD", 3) {
            let model = OldMeetingsModel()
            model.store = store
        }
        try await Self.run(
            "\(tag) first list NEW", 3,
            before: { store.listed.withLock { $0 = ListedMeetings() } }
        ) {
            let model = MeetingsModel()
            await model.take(store)
        }
        let old = OldMeetingsModel()
        let new = MeetingsModel()
        old.store = store
        await new.take(store)
        func expectSame(_ step: Comment) {
            #expect(old.rows == new.rows, step)
            #expect(old.sections == new.sections, step)
            #expect(old.hasOlder == new.hasOlder, step)
            #expect(
                old.conversation?.turns.map(\.text) == new.conversation?.turns.map(\.text), step)
            #expect(old.conversation?.turns.map(\.id) == new.conversation?.turns.map(\.id), step)
            #expect(
                old.conversation?.turns.map(\.speaker) == new.conversation?.turns.map(\.speaker),
                step)
            #expect(old.conversation?.people == new.conversation?.people, step)
        }
        expectSame("first list")

        var next = 600
        func say(_ lines: Int = 1) throws {
            try Kit.addLines(lines, to: live, in: store, from: next)
            next += lines
        }
        try await Self.run("\(tag) live line, list on screen OLD", 10, before: { try say() }) {
            old.reload()
        }
        try await Self.run("\(tag) live line, list on screen NEW", 10, before: { try say() }) {
            await new.refresh()
        }
        for length in count == 500 ? [650, 2_160, 5_760] : [650, 5_760] {
            if length > next { try say(length - next) }
            let call = "\(tag) live call of \(length) lines"
            old.open(live)
            new.open(live)
            try await Self.run("\(call), a line OLD", 10, before: { try say() }) { old.reload() }
            try await Self.run("\(call), a line NEW", 10, before: { try say() }) {
                await new.refresh()
            }
            old.reload()
            await new.refresh()
            expectSame("a live call")
            try await Self.run("\(call), click it OLD", 10) { old.open(live) }
            try await Self.run("\(call), click it NEW", 10) { new.open(live) }
            try await Self.run("\(call), click a finished one OLD", 10) { old.open(ids[4]) }
            try await Self.run("\(call), click a finished one NEW", 10) { new.open(ids[4]) }
            expectSame("a finished meeting")
            try await Self.run("\(call), reload on main (prune, delete, rename) NEW", 10) {
                new.reload()
            }
            try Kit.measure("\(call) split: meetings(limit 1)", 10) {
                _ = try store.meetings(limit: 1)
            }
            try Kit.measure("\(call) split: meeting without words", 10) {
                _ = try store.meeting(id: live, words: false)
            }
            old.open(live)
            new.open(live)
            for isNew in [false, true] {
                let kind = isNew ? "NEW" : "OLD"
                let counter = BenchCounter()
                let following = Task { @MainActor in
                    for await _ in Observations({ counter.lines }) {
                        if isNew { await new.refresh() } else { old.reload() }
                    }
                }
                let held = try await Self.gap {
                    let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
                    for _ in 0..<20 {
                        let at = Double(next) * 5
                        next += 1
                        _ = try await store.onQueue {
                            try $0.appendLine(
                                to: live, track: .call, start: at, end: at + 4,
                                heard: Kit.text(3), text: Kit.text(3),
                                words: Kit.meetingWords(3, at: at))
                        }
                        counter.lines += 1
                    }
                    let whole = try store.meeting(id: live, words: false)?.lines.count
                    while (isNew ? new.conversation : old.conversation)?.transcript.lines.count
                        != whole
                    {
                        try await Task.sleep(for: .milliseconds(1))
                        if Self.ms(start) > 60_000 {
                            Issue.record("burst never shown")
                            break
                        }
                    }
                    print("BENCH \(call), burst of 20 \(kind) shown after \(Self.ms(start)) ms")
                }
                following.cancel()
                print("BENCH \(call), burst of 20 \(kind) | main held \(held) ms")
            }
        }

        var turn = 0
        func other() -> String {
            turn += 1
            return "Wendle \(turn + 10)"
        }
        old.open(ids[4])
        new.open(ids[4])
        let voice = try #require(new.conversation?.people.last?.voice)
        try await Self.run("\(tag) rename OLD", 10) { old.rename(voice, to: other(), undo: nil) }
        try await Self.run("\(tag) rename NEW", 10) { new.rename(voice, to: other(), undo: nil) }
        #expect(new.error == nil)
        old.reload()
        expectSame("a rename")
        new.close()
        old.close()
        for (name, isNew) in [("OLD", false), ("NEW", true)] {
            var stored: StoredMeeting?
            try await Self.run(
                "\(tag) delete \(name)", 5, before: { if let stored { try store.restore(stored) } }
            ) {
                stored = isNew ? new.delete(ids[6]) : old.delete(ids[6])
            }
            if let stored { try store.restore(stored) }
        }
        if count == 500 {
            for (name, isNew) in [("OLD", false), ("NEW", true)] {
                var held: [Double] = []
                for _ in 0..<3 {
                    try say()
                    let export = Task { try await store.onQueue { _ = try $0.exportSnapshot() } }
                    try await Task.sleep(for: .milliseconds(100))
                    held.append(
                        try await Self.gap {
                            if isNew { await new.refresh() } else { old.reload() }
                        })
                    try await export.value
                }
                Self.line("\(tag) a line while the store exports \(name) | main held", held)
            }
        }
        if count == 3_000 {
            for (name, isNew) in [("OLD", false), ("NEW", true)] {
                var held: [Double] = []
                for page in 2...5 {
                    held.append(
                        try await Self.gap {
                            if isNew { new.loadOlder() } else { old.loadOlder() }
                            while (isNew ? new.rows : old.rows).count < page * 200 {
                                try await Task.sleep(for: .milliseconds(1))
                            }
                        })
                }
                print("BENCH \(tag) older pages 2 to 5 \(name) | main held \(held) ms")
            }
            expectSame("older pages")
        }
        try Kit.measure("\(tag) INDEX build, You lines only", 1) {
            try store.queue.write {
                try $0.execute(
                    sql: """
                        CREATE INDEX bench_you ON meeting_lines(meetingID, startSeconds)
                        WHERE track = 'you' AND speakerID IS NOT NULL
                        """)
            }
        }
        try Kit.measure("\(tag) INDEX first list with it", 5) {
            _ = try store.meetings(limit: 201)
        }
        print("BENCH \(tag) done, file \(Kit.megabytes(of: folder)) MB")
    }

    @Test func writesWithAndWithoutTheTriggers() throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-bench-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try TakeStore(directory: folder, custody: InMemoryKeyCustody())
        defer { try? store.close() }
        let ids = try Kit.seedMeetings(500, lines: 600, into: store, now: AppClock.now)
        let long = try #require(try store.storedMeeting(id: ids[5]))
        var next = 600
        for kind in ["with", "without", "with again"] {
            if kind == "without" {
                try store.queue.write { db in
                    let names = try String.fetchAll(
                        db, sql: "SELECT name FROM temp.sqlite_master WHERE type = 'trigger'")
                    #expect(names.count == 9)
                    for name in names { try db.execute(sql: "DROP TRIGGER temp.\(name)") }
                }
            }
            if kind == "with again" {
                try store.queue.write { try $0.execute(sql: "DROP TABLE temp.changed_meetings") }
                try store.queue.write(ListedMeetings.watch)
            }
            try Kit.measure("a line stored, \(kind) triggers", 100) {
                try Kit.addLines(1, to: ids[0], in: store, from: next)
                next += 1
            }
            try Kit.measure("600-line meeting deleted and restored, \(kind) triggers", 5) {
                try store.deleteMeeting(id: ids[5])
                try store.restore(long)
            }
            try Kit.measure("Delete All of 300,000 lines, \(kind) triggers", 3) {
                try store.queue.inTransaction { db in
                    try db.execute(sql: "DELETE FROM meetings")
                    return .rollback
                }
            }
        }
    }

    @Test(arguments: [3_600, 5_760]) func oneVoiceWithNoFullStops(count: Int) throws {
        let lines = (0..<count).map {
            MeetingLineRecord(
                id: Int64($0 + 1), track: .call, start: Double($0) * 5, end: Double($0) * 5 + 4.5,
                heard: "", text: Kit.text($0))
        }
        let transcript = MeetingTranscript(
            meeting: MeetingRecord(startedAt: .now, locale: "en-US"), speakers: [], lines: lines)
        #expect(MeetingConversation(transcript).turns.count == 1)
        Kit.measure("turns of one voice of \(count) lines with no sentence ends NEW", 5) {
            _ = MeetingConversation(transcript)
        }
    }
}

// ADR 0011 D364
@Observable
final class OldMeetingsModel {
    nonisolated struct Progress: Equatable, Sendable {
        let phase: MeetingCoordinator.Phase
        let lines: Int
        // ADR 0016 D28
        let speakers: Int
        // ADR 0011 D423
        let title: String?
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
    @ObservationIgnored private var shown = OldMeetingsModel.limit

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
            let summaries = try store.oldMeetings(limit: shown + 1)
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
                speakers: meetings.speakersKept, title: meetings.eventTitle)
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

extension TakeStore {
    func oldMeetings(
        limit: Int, before: Date? = nil, beforeID: UUID? = nil
    ) throws
        -> [MeetingSummary]
    {
        try queue.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT meetings.*,
                        (SELECT COUNT(*) FROM meeting_lines WHERE meetingID = meetings.id)
                            AS lineCount,
                        (SELECT MAX(endSeconds) FROM meeting_lines WHERE meetingID = meetings.id)
                            AS lastEnd,
                        (SELECT text FROM meeting_lines WHERE meetingID = meetings.id
                            ORDER BY startSeconds, id LIMIT 1) AS firstLine,
                        (SELECT text FROM meeting_lines WHERE meetingID = meetings.id
                            ORDER BY startSeconds DESC, id DESC LIMIT 1) AS lastLine,
                        (SELECT speakerID FROM meeting_lines WHERE meetingID = meetings.id
                            AND track = 'you' AND speakerID IS NOT NULL
                            ORDER BY startSeconds, id LIMIT 1) AS you
                    FROM meetings WHERE (startedAt, id) < (?, ?)
                    ORDER BY startedAt DESC, id DESC LIMIT ?
                    """,
                arguments: [
                    before?.timeIntervalSinceReferenceDate ?? Double.infinity,
                    beforeID?.uuidString ?? "", limit,
                ])
            let meetings = try rows.map { try MeetingRow(row: $0).record() }
            let speakers = try Self.oldSpeakers(of: meetings.map(\.id), db)
            return zip(rows, meetings).map { row, meeting in
                let lastEnd: Double? = row["lastEnd"]
                return MeetingSummary(
                    meeting: meeting,
                    duration: meeting.endedAt.map { $0.timeIntervalSince(meeting.startedAt) }
                        ?? lastEnd ?? 0,
                    lineCount: row["lineCount"], speakers: speakers[meeting.id] ?? [],
                    firstLine: row["firstLine"], lastLine: row["lastLine"],
                    you: (row["you"] as String?).flatMap(UUID.init(uuidString:)))
            }
        }
    }

    private static func oldSpeakers(
        of meetings: [UUID], _ db: Database
    ) throws -> [UUID:
        [MeetingSpeakerRecord]]
    {
        guard !meetings.isEmpty else { return [:] }
        return try oldByMeeting(
            MeetingSpeakerRow.fetchAll(
                db,
                sql: """
                    SELECT * FROM meeting_speakers
                    WHERE meetingID IN (\(databaseQuestionMarks(count: meetings.count)))
                    ORDER BY label
                    """,
                arguments: StatementArguments(meetings.map(\.uuidString))))
    }

    private static func oldByMeeting(
        _ rows: [MeetingSpeakerRow]
    ) throws -> [UUID:
        [MeetingSpeakerRecord]]
    {
        var speakers: [UUID: [MeetingSpeakerRecord]] = [:]
        for row in rows {
            guard let meeting = UUID(uuidString: row.meetingID) else {
                throw TakeStoreError.corruptRow(id: row.id, reason: "meeting id is not a UUID")
            }
            speakers[meeting, default: []].append(try row.record())
        }
        return speakers
    }

}

nonisolated enum DatabaseBenchKit {
    static let vocabulary = [
        "plim", "the", "vorrel", "and", "grask", "it", "twice", "before", "a", "munted", "sollow",
        "reaches", "every", "tarn", "with", "no", "drellick", "left", "over", "so", "we", "can",
        "bring", "that", "forward", "to", "next", "week", "wendle", "agrees",
    ]

    static func text(_ index: Int, words: Int = 24) -> String {
        (0..<words).map { vocabulary[(index &* 7 &+ $0 &* (index % 11 + 1)) % vocabulary.count] }
            .joined(separator: " ")
    }

    static func meetingWords(_ index: Int, at start: Double) -> [MeetingWord] {
        text(index).split(separator: " ").enumerated().map {
            MeetingWord(
                text: String($1), start: start + Double($0) * 0.3,
                end: start + Double($0) * 0.3 + 0.2)
        }
    }

    static func seedMeetings(
        _ count: Int, lines: Int, into store: TakeStore, now: Date
    ) throws -> [UUID] {
        let ids = (0..<count).map { _ in UUID() }
        let words = try (0..<100).map { try MeetingLineRow.data(meetingWords($0, at: 1000)) }
        let texts = (0..<lines).map { text($0) }
        let voice = (0..<256).map { Float(($0 * 37) % 100) / 100 - 0.5 }
        try store.queue.write { db in
            let insert = try db.makeStatement(sql: insertLine)
            for index in stride(from: count - 1, through: 0, by: -1) {
                let id = ids[index]
                let started = now.addingTimeInterval(-Double(index) * 28_800 - 3600)
                let meeting = MeetingRecord(
                    id: id, startedAt: started,
                    endedAt: index == 0 ? nil : started.addingTimeInterval(3000),
                    title: "Plan \(index)", appBundleID: "com.example.call", appName: "Call",
                    state: index == 0 ? .recording : .ready, locale: "en-US")
                try MeetingRow(meeting).insert(db)
                let speakers = (1...5).map {
                    MeetingSpeakerRecord(
                        label: $0, name: $0 < 4 ? "Wendle \($0)" : nil,
                        nameSource: $0 < 4 ? .meet : nil, voice: voice, speech: 300)
                }
                for speaker in speakers {
                    try MeetingSpeakerRow(speaker, meetingID: id).insert(db)
                }
                let key = id.uuidString
                let voices = speakers.map(\.id.uuidString)
                for line in 0..<lines {
                    let you = line % 3 == 0
                    try insert.execute(arguments: [
                        key, you ? "you" : "call",
                        you ? nil : voices[line % 5], Double(line) * 5,
                        Double(line) * 5 + 4.5, texts[line], texts[line], words[line % 100],
                    ])
                }
            }
        }
        return ids
    }

    static let insertLine = """
        INSERT INTO meeting_lines
            (meetingID, track, speakerID, startSeconds, endSeconds, heard, text, words)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?)
        """

    static func addLines(_ count: Int, to id: UUID, in store: TakeStore, from first: Int) throws {
        try store.queue.write { db in
            for line in first..<(first + count) {
                try db.execute(
                    sql: insertLine,
                    arguments: [
                        id.uuidString, line % 3 == 0 ? "you" : "call", nil, Double(line) * 5,
                        Double(line) * 5 + 4.5, text(line), text(line),
                        try MeetingLineRow.data(meetingWords(line, at: Double(line) * 5)),
                    ])
            }
        }
    }

    static func measure(_ name: String, _ runs: Int, _ body: () throws -> Void) rethrows {
        var times: [Double] = []
        let work = instructions()
        for _ in 0..<runs {
            let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            try body()
            times.append(Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - start) / 1e6)
        }
        report(name, times, Double(instructions() - work) / Double(runs) / 1e6)
    }

    private static func report(_ name: String, _ times: [Double], _ work: Double) {
        let sorted = times.sorted()
        print(
            "BENCH \(name): "
                + String(
                    format: "median %.2f ms, worst %.2f ms, %.1f M instructions, n=%d",
                    sorted[sorted.count / 2], sorted[sorted.count - 1], work, sorted.count))
    }

    private static func usage() -> rusage_info_v4 {
        var info = rusage_info_v4()
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        return info
    }

    static func instructions() -> UInt64 { usage().ri_instructions }

    static func footprint() -> Int { Int(usage().ri_phys_footprint) }

    static func megabytes(of folder: URL) -> Int {
        let path = folder.appending(path: TakeStore.databaseName).path(percentEncoded: false)
        let size = try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int
        return (size ?? 0) / 1_000_000
    }

    static func withFolder(_ body: (URL) throws -> Void) throws {
        let url = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-bench-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: url) }
        try body(url)
    }
}
