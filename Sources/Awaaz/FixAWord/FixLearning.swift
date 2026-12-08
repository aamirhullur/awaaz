import AppKit
import AwaazContext
import AwaazCore
import AwaazInsert
import AwaazStore
import AwaazWriting
import Foundation
import os

// ADR 0009 D4
final class FixLearning {
    // ADR 0009 D5
    struct PastedTake {
        let shaped: ShapedText
        let locale: Locale
        let fromFallback: Bool
        // ADR 0009 D6
        let fromWritingMode: Bool
    }

    struct LearnedChange: Equatable {
        enum Saved: Equatable {
            case rule(spoken: String)
            case word(String, heard: String?)
        }

        let saved: Saved
        let pasted: String
        let typed: String
        let putBack: Receipt?
    }

    static let rememberedTakes = 8
    // ADR 0009 D7
    static let freshFor: TimeInterval = 10
    // ADR 0009 D8
    static let noticesBeforeQuiet = 3
    static let quietWindow: TimeInterval = 10 * 60
    static let revertsBeforeRemoval = 2
    static let queueTick: Duration = .milliseconds(100)
    static let firstNoticeKey = "learn.firstNoticeShown"

    private enum Subject {
        case added([LearnedChange])
        case misfire(ReplacementRecord)
    }

    // ADR 0009 D9
    private struct Queued {
        let message: UUID
        var takes: [UUID] = []
        var bundleID: String?
        var endedAt: Date
        // ADR 0009 D10
        var added: [UUID: [LearnedChange]] = [:]
        // ADR 0009 D11
        var misfires: [UUID: ReplacementRecord] = [:]
        var weighing = 0
        // ADR 0009 D12
        var hasShown = false
        var firstEver = false

        var words: [LearnedChange] {
            takes.flatMap { added[$0] ?? [] }
        }

        var learnedARule: Bool {
            words.contains {
                if case .rule = $0.saved { true } else { false }
            }
        }

        // ADR 0009 D13
        var parts: [Queued] {
            guard !learnedARule, !words.isEmpty,
                takes.contains(where: { misfires[$0] != nil })
            else { return [self] }
            var asking = self
            asking.added = [:]
            var adding = self
            adding.misfires = [:]
            return [asking, adding]
        }

        // ADR 0009 D14
        var subject: Subject? {
            let words = words
            if !learnedARule, let misfire = takes.lazy.compactMap({ misfires[$0] }).first {
                return .misfire(misfire)
            }
            return words.isEmpty ? nil : .added(words)
        }
    }

    private enum Step {
        case undo([LearnedChange])
        case putBack(Receipt, old: String)
        case remove(ReplacementRecord)
    }

    private struct Shown {
        let notice: PreviewNotice
        // ADR 0009 D15
        let takes: [UUID]
        let step: Step
        let source: Queued?
    }

    // ADR 0009 D16
    var isOn = false {
        didSet {
            guard isOn != oldValue, !isOn else { return }
            stop()
            logger.info("learning from fixes is off, the field watcher stopped")
        }
    }
    var store: TakeStore? {
        didSet { refreshReach() }
    }
    var isTakeRunning: () -> Bool = { false }
    var latestPaste: () -> UUID? = { nil }
    var outcomesChanged: () -> Void = {}

    private let preview: PreviewModel
    private let vocabulary: VocabularyModel
    private let writes: OwnWriteRelay
    private let paster: Paster
    private let undoer: Undoer
    private let fieldEditor: any FieldEditing
    private let learner: FixLearner
    private let makeWatcher:
        (@escaping @MainActor @Sendable (FieldWatchResult) -> Void) -> any FieldWatching
    private let frontmostBundleID: () -> String?
    private let focus: @Sendable () -> FocusSnapshot?
    private let defaults: UserDefaults
    private var watcher: (any FieldWatching)?
    private var takes: [(id: UUID, take: PastedTake)] = []
    private var reach: Set<String> = []
    private var noticed: [UUID] = []
    private var noticeTimes: [Date] = []
    private var gathering: [UUID: Queued] = [:]
    private var weighs: [UUID: Task<Void, Never>] = [:]
    private var queued: [Queued] = []
    private var queueTask: Task<Void, Never>?
    private var shown: Shown?
    private var noticeStep: UUID?
    private let logger = Logger.learn
    private let clock: any Clock<Duration>

    // ADR 0009 D17
    init(
        preview: PreviewModel, vocabulary: VocabularyModel, writes: OwnWriteRelay, paster: Paster,
        undoer: Undoer, parts: TakeCoordinator.Parts
    ) {
        self.preview = preview
        self.vocabulary = vocabulary
        self.writes = writes
        self.paster = paster
        self.undoer = undoer
        fieldEditor = parts.fieldEditor
        learner = FixLearner(spellChecker: parts.spellChecker)
        makeWatcher = parts.watcher
        let accessibility = parts.accessibility
        frontmostBundleID = { accessibility.frontmostApp()?.bundleID }
        let focus = parts.focus
        self.focus = { focus.snapshot() }
        defaults = parts.defaults
        clock = parts.clock
    }

    func matcherReplacements(_ vocabulary: Vocabulary) -> [Replacement] {
        let learned = vocabulary.learnedReplacements.filter { reach.contains($0.spoken) }
        return vocabulary.typedReplacements + learned
    }

    // ADR 0009 D18
    func takeWillStart() {
        watcher?.takeWillStart()
        if let shown, preview.phase == .notice(shown.notice), let source = shown.source {
            logger.info(
                "notice for message \(source.message, privacy: .public) waits: a take started")
            queued.insert(source, at: 0)
            showWhenFree()
        }
        shown = nil
        noticeStep = nil
    }

    func pasted(_ receipt: Receipt, take id: UUID, _ take: PastedTake) {
        guard isOn else { return }
        guard DictionaryMatcher.applies(to: take.locale), !take.fromFallback,
            !take.fromWritingMode
        else {
            logger.debug("not watching take \(id, privacy: .public): it cannot teach")
            return
        }
        takes.append((id, take))
        if takes.count > Self.rememberedTakes {
            takes.removeFirst(takes.count - Self.rememberedTakes)
        }
        startWatcher().watch(receipt, take: id)
    }

    func recordFirings(in shaped: ShapedText) {
        guard let store else { return }
        var spoken: [String] = []
        let matcherRules = matcherReplacements(vocabulary.vocabulary)
        for span in shaped.spans {
            let fired: String?
            switch span.origin {
            case .replacement(let rule):
                fired = rule.spoken
            case .matcher(let term):
                // ADR 0009 D19
                fired =
                    Self.rule(
                        theMatcherWrote: term, over: shaped.heardText(in: span.heardRange),
                        rules: matcherRules, words: vocabulary.vocabulary.words)?.spoken
            case .heard, .snippet, .command:
                fired = nil
            }
            if let fired, !spoken.contains(fired) {
                spoken.append(fired)
            }
        }
        guard !spoken.isEmpty else { return }
        let learned = Set(vocabulary.vocabulary.learned)
        Task { [logger] in
            do {
                try await Self.recordFirings(spoken, in: store)
            } catch {
                logger.error("rule firings not recorded: \(error)")
                return
            }
            if spoken.contains(where: learned.contains) { refreshReach() }
        }
    }

    // ADR 0009 D20
    static func rule(
        theMatcherWrote term: String, over heard: String, rules: [Replacement], words: [String]
    ) -> Replacement? {
        let writing = rules.filter { $0.written == term }
        let heard = Replacement.key(heard)
        if let said = writing.first(where: { Replacement.key($0.spoken) == heard }) {
            return said
        }
        if heard.hasSuffix("'s") || heard.hasSuffix("\u{2019}s"),
            let said = writing.first(where: { Replacement.key($0.spoken) == heard.dropLast(2) })
        {
            return said
        }
        guard !words.contains(term), writing.count == 1, heard != Replacement.key(term) else {
            return nil
        }
        return writing.first
    }

    func stop() {
        watcher?.stop()
        watcher = nil
        writes.watcher = nil
        takes.removeAll()
        gathering.removeAll()
        queued.removeAll()
        queueTask?.cancel()
    }

    private func startWatcher() -> any FieldWatching {
        if let watcher { return watcher }
        let made = makeWatcher { [weak self] result in self?.watched(result) }
        watcher = made
        writes.watcher = made
        return made
    }

    // ADR 0009 D21
    func watched(_ result: FieldWatchResult) {
        let message = result.message
        var gathered =
            gathering[message]
            ?? Queued(message: message, bundleID: result.bundleID, endedAt: result.endedAt)
        gathered.takes.append(result.take)
        gathered.endedAt = max(gathered.endedAt, result.endedAt)
        gathered.weighing += 1
        gathering[message] = gathered
        let weigh = UUID()
        weighs[weigh] = Task {
            await learn(from: result)
            settle(message)
            weighs[weigh] = nil
        }
    }

    func weighed() async {
        while let weigh = weighs.values.first {
            await weigh.value
        }
    }

    private func learn(from result: FieldWatchResult) async {
        guard let index = takes.firstIndex(where: { $0.id == result.take }) else { return }
        let take = takes.remove(at: index).take
        guard isOn, let store else { return }
        guard result.isEdited else {
            logger.debug("take \(result.take, privacy: .public) was left as pasted")
            return
        }
        guard result.isAllUser else {
            logger.info("take \(result.take, privacy: .public) was edited by other software")
            return
        }
        // ADR 0009 D22
        if AppFlavor.current == .dev {
            logger.notice(
                "take \(result.take, privacy: .public) in \(result.appName ?? "?", privacy: .public) ended \(String(describing: result.ending), privacy: .public): before [\(result.pasted, privacy: .public)] after [\(result.final, privacy: .public)]"
            )
        }
        let fix = ObservedFix(
            before: result.pasted, after: result.final, shaped: take.shaped, takeID: result.take,
            locale: take.locale, fromFallback: take.fromFallback,
            fromWritingMode: take.fromWritingMode)
        do {
            let candidates = try await Self.weigh(fix, in: store, with: learner)
            act(on: candidates, fix: fix, result: result)
        } catch {
            logger.error("fix on take \(result.take, privacy: .public) not weighed: \(error)")
        }
    }

    private func settle(_ message: UUID) {
        guard var gathered = gathering[message] else { return }
        gathered.weighing -= 1
        guard gathered.weighing == 0 else {
            gathering[message] = gathered
            return
        }
        gathering[message] = nil
        for part in gathered.parts where part.subject != nil {
            queue(part)
        }
    }

    // ADR 0009 D23
    private func act(on candidates: [FixCandidate], fix: ObservedFix, result: FieldWatchResult) {
        guard let store else { return }
        var added: [LearnedChange] = []
        var misfired: ReplacementRecord?
        var changed = false
        // ADR 0009 D24
        var words = Set(vocabulary.vocabulary.words)
        var reverted: Set<String> = []
        var outcomes = 0
        for candidate in candidates {
            log(candidate, of: fix)
            func keep(
                _ kind: FixOutcome.Kind, spoken: String? = nil, written: String? = nil,
                reverts: Int = 0
            ) throws {
                try store.recordFixOutcome(
                    FixOutcome(
                        takeID: result.take, kind: kind, pasted: candidate.pasted,
                        typed: candidate.typed, spoken: spoken, written: written,
                        range: candidate.range, reverts: reverts))
                outcomes += 1
            }
            do {
                switch candidate.decision {
                case .learn(let heard, let written, _):
                    let outcome = try store.learnReplacement(
                        Replacement(spoken: heard, written: written),
                        appBundleID: result.bundleID, appName: result.appName,
                        takeID: result.take)
                    switch outcome {
                    case .added, .replaced:
                        changed = true
                        added.append(
                            LearnedChange(
                                saved: .rule(spoken: heard), pasted: candidate.pasted,
                                typed: candidate.typed,
                                putBack: Self.putBackReceipt(for: candidate.typed, in: result)))
                        try keep(.learned, spoken: heard, written: written)
                    case .unchanged, .keptTyped:
                        logger.info("take \(result.take, privacy: .public): the rule was there")
                    }
                case .pending(let heard, let written, let reason):
                    try store.recordPendingFix(
                        PendingFix(
                            heard: heard, written: written, takeID: result.take,
                            appBundleID: result.bundleID, appName: result.appName))
                    // ADR 0009 D25
                    if reason == .needsRepeatedFix { try keep(.everydayWords) }
                case .misfire(let misfire, _):
                    // ADR 0009 D26
                    guard let record = try Self.record(of: misfire, in: store),
                        !reverted.contains(record.replacement.spoken)
                    else { break }
                    let reverts = try store.recordRevert(spoken: record.replacement.spoken)
                    // ADR 0009 D27
                    reverted.insert(record.replacement.spoken)
                    if record.origin == .learned, reverts >= Self.revertsBeforeRemoval {
                        try store.removeReplacement(
                            spoken: record.replacement.spoken, neverLearn: false)
                        changed = true
                        logger.notice(
                            "take \(result.take, privacy: .public): a learned rule changed back \(reverts) times, removed"
                        )
                        try keep(
                            .ruleRemoved, spoken: record.replacement.spoken,
                            written: record.replacement.written, reverts: reverts)
                    } else {
                        misfired = misfired ?? record
                    }
                case .reject(.addWrittenAsWord(let word, let cause)):
                    // ADR 0009 D28
                    if words.insert(word).inserted {
                        try store.learnWord(
                            word, heard: candidate.heard, appBundleID: result.bundleID,
                            appName: result.appName, takeID: result.take)
                        changed = true
                        added.append(
                            LearnedChange(
                                saved: .word(word, heard: candidate.heard),
                                pasted: candidate.pasted,
                                typed: candidate.typed,
                                putBack: Self.putBackReceipt(for: candidate.typed, in: result)))
                    }
                    // ADR 0009 D29
                    if let heard = candidate.heard {
                        try keep(
                            cause == .commonHeard ? .addedWord : .addedDigitWord, spoken: heard,
                            written: word)
                    }
                case .reject(.commonHeard):
                    try keep(.everydayWords)
                case .reject:
                    break
                }
            } catch {
                logger.error("fix on take \(result.take, privacy: .public) not saved: \(error)")
            }
        }
        if changed {
            vocabulary.reload()
            refreshReach()
        }
        if outcomes > 0 { outcomesChanged() }
        gathering[result.message]?.added[result.take] = added
        gathering[result.message]?.misfires[result.take] = misfired
    }

    // ADR 0009 D30
    private func log(_ candidate: FixCandidate, of fix: ObservedFix) {
        let take = fix.takeID
        let code = candidate.decision.code
        guard candidate.pasted != fix.before else {
            logger.notice("fix on take \(take, privacy: .public): \(code, privacy: .public)")
            return
        }
        let heard = Self.heard(in: candidate.decision) ?? candidate.pasted
        let written = Self.written(in: candidate.decision) ?? candidate.typed
        if AppFlavor.current == .dev {
            logger.notice(
                "fix on take \(take, privacy: .public): \(code, privacy: .public), heard \(heard, privacy: .public), written \(written, privacy: .public)"
            )
        } else {
            logger.notice(
                "fix on take \(take, privacy: .public): \(code, privacy: .public), heard \(heard, privacy: .private), written \(written, privacy: .private)"
            )
        }
    }

    private func queue(_ notice: Queued) {
        guard !noticed.contains(notice.message) else { return }
        let now = Date.now
        noticeTimes.removeAll { now.timeIntervalSince($0) > Self.quietWindow }
        guard notice.learnedARule || noticeTimes.count < Self.noticesBeforeQuiet else {
            logger.info(
                "message \(notice.message, privacy: .public) learned quietly: notices are quiet")
            return
        }
        queued.append(notice)
        showWhenFree()
    }

    private func showWhenFree() {
        queueTask?.cancel()
        queueTask = Task { await waitForThePill() }
    }

    // ADR 0009 D31
    private func waitForThePill() async {
        while let next = queued.first, !Task.isCancelled {
            guard Date.now.timeIntervalSince(next.endedAt) < Self.freshFor,
                let bundleID = next.bundleID, frontmostBundleID() == bundleID
            else {
                logger.info(
                    "message \(next.message, privacy: .public) learned quietly: it was sent too long ago or its app is not in front"
                )
                queued.removeFirst()
                // ADR 0009 D32
                if next.hasShown { setNoticed(false, takes: next.takes) }
                continue
            }
            if !isTakeRunning(), preview.phase == .idle {
                queued.removeFirst()
                show(next)
                continue
            }
            try? await clock.sleep(for: Self.queueTick)
        }
    }

    private func show(_ queued: Queued) {
        var queued = queued
        if !queued.hasShown {
            noticed.append(queued.message)
            if noticed.count > Self.rememberedTakes { noticed.removeFirst() }
            noticeTimes.append(.now)
            queued.firstEver = !defaults.bool(forKey: Self.firstNoticeKey)
            queued.hasShown = true
        }
        let ownsKeys = latestPaste().map(queued.takes.contains) ?? false
        switch queued.subject {
        case .added(let changes):
            defaults.set(true, forKey: Self.firstNoticeKey)
            setNoticed(true, takes: queued.takes)
            let notice = PreviewNotice.added(
                changes.map { PreviewNotice.Change(old: $0.pasted, new: $0.typed) },
                ownsKeys: ownsKeys, firstEver: queued.firstEver)
            present(notice, takes: queued.takes, step: .undo(changes), source: queued)
        case .misfire(let record):
            present(
                .misfire(written: record.replacement.written, rule: Self.describe(record)),
                takes: queued.takes, step: .remove(record), source: queued)
        case nil:
            break
        }
    }

    private func present(
        _ notice: PreviewNotice, takes: [UUID], step: Step? = nil, source: Queued? = nil
    ) {
        let notice = notice.forVoiceOver(NSWorkspace.shared.isVoiceOverEnabled)
        shown = step.map { Shown(notice: notice, takes: takes, step: $0, source: source) }
        preview.noticeAction =
            step == nil
            ? nil
            : { [weak self] in
                Task.immediate { await self?.tapped(notice) }
            }
        preview.showAlone(.notice(notice))
    }

    // ADR 0009 D33
    func undoKeyPressed() async -> Bool {
        if noticeStep != nil {
            logger.info("undo key kept by the notice: its step is still running")
            return true
        }
        guard let shown, preview.phase == .notice(shown.notice), let latest = latestPaste(),
            shown.takes.contains(latest)
        else { return false }
        switch shown.step {
        case .undo, .putBack:
            await take(shown)
            return true
        case .remove:
            return false
        }
    }

    private func tapped(_ notice: PreviewNotice) async {
        guard let shown, shown.notice == notice, preview.phase == .notice(notice) else { return }
        await take(shown)
    }

    private func take(_ shown: Shown) async {
        self.shown = nil
        let step = UUID()
        noticeStep = step
        defer { if noticeStep == step { noticeStep = nil } }
        switch shown.step {
        case .undo(let changes):
            await undo(changes, takes: shown.takes, step: step)
        case .putBack(let receipt, let old):
            await putBack(receipt, old: old, step: step)
        case .remove(let record):
            remove(record)
        }
    }

    // ADR 0009 D34
    private func undo(_ changes: [LearnedChange], takes: [UUID], step: UUID) async {
        guard let store else { return }
        var undone: [(rule: Replacement, restored: Replacement?, neverLearn: Bool)] = []
        var wordNeverLearned = false
        for change in changes {
            do {
                let spoken: String
                switch change.saved {
                case .rule(let rule):
                    spoken = rule
                case .word(let word, heard: nil):
                    try store.removeWord(word)
                    logger.info("removed a dictionary word from its notice")
                    continue
                case .word(let word, let heard?):
                    let neverLearn = try store.undoAddedWord(word, heard: heard)
                    wordNeverLearned = wordNeverLearned || neverLearn
                    logger.info(
                        "removed a dictionary word from its notice\(neverLearn ? ", never learn" : "", privacy: .public)"
                    )
                    continue
                }
                if case .undone(let rule, let restored, let neverLearn) = try store.undoLearned(
                    spoken: spoken)
                {
                    undone.append((rule, restored, neverLearn))
                    logger.info(
                        "undid a learned rule from its notice\(restored == nil ? "" : ", the one before is back", privacy: .public)\(neverLearn ? ", never learn" : "", privacy: .public)"
                    )
                }
            } catch {
                logger.error("undo of a learned rule failed: \(error)")
            }
        }
        vocabulary.reload()
        refreshReach()
        if wordNeverLearned || undone.contains(where: \.neverLearn) {
            present(.undoneTwice, takes: takes)
        } else if let first = changes.first, let back = undone.first(where: { $0.restored != nil }),
            let restored = back.restored
        {
            let heard =
                changes.first { $0.saved == .rule(spoken: back.rule.spoken) }?.pasted
                ?? first.pasted
            present(.ruleBack(heard: heard, written: restored.written), takes: takes)
        } else if changes.count == 1, let change = changes.first, let receipt = change.putBack {
            let putsBack = await canPutBack(receipt)
            // ADR 0005 D253
            guard noticeStep == step else {
                logger.info("removed notice not shown: a newer take started")
                return
            }
            if putsBack {
                present(
                    .removed(puttingBack: change.pasted), takes: takes,
                    step: .putBack(receipt, old: change.pasted))
            } else {
                present(.removed, takes: takes)
            }
        } else {
            present(.removed, takes: takes)
        }
    }

    // ADR 0009 D35
    func undoLearned(spoken: String) {
        guard let store else { return }
        do {
            if case .undone(_, let restored, let neverLearn) = try store.undoLearned(
                spoken: spoken)
            {
                logger.info(
                    "undid a learned rule from its take\(restored == nil ? "" : ", the one before is back", privacy: .public)\(neverLearn ? ", never learn" : "", privacy: .public)"
                )
            }
        } catch {
            logger.error("undo of a learned rule failed: \(error)")
        }
        vocabulary.reload()
        refreshReach()
    }

    private func canPutBack(_ receipt: Receipt) async -> Bool {
        let field = await fieldEditor.focusedField(for: receipt)
        let decision = UndoPolicy.decide(
            receipt: receipt, frontmostBundleID: fieldEditor.frontmostBundleID(), field: field)
        if case .delete = decision { return true }
        return false
    }

    private func putBack(_ receipt: Receipt, old: String, step: UUID) async {
        let outcome = await putBackShowing(receipt, old: old)
        // ADR 0005 D253
        guard noticeStep == step else {
            logger.info("put back outcome not shown: a newer take started")
            return
        }
        preview.showAlone(outcome)
    }

    private func putBackShowing(_ receipt: Receipt, old: String) async -> PreviewPhase {
        let undo = await undoer.undoNamingField(receipt)
        guard undo.outcome == .undone, let deleted = undo.field else {
            logger.notice("put back refused")
            return PreviewPhase.afterUndo(undo.outcome)
        }
        let fieldEditor = fieldEditor
        let focus = focus
        // ADR 0005 D254
        let read = await AccessibilityRequests.ask(deleted.pid) {
            () -> (isThere: Bool, focus: FocusSnapshot?) in
            let now = focus()
            guard receipt.bundleID == fieldEditor.frontmostBundleID(),
                fieldEditor.focusedField()?.element == deleted
            else { return (false, nil) }
            return (true, now)
        }
        guard read.isThere, receipt.bundleID == fieldEditor.frontmostBundleID() else {
            logger.notice("put back left the word on the clipboard: the focus left its field")
            do {
                try paster.copy(old)
                return .clipboardFallback
            } catch {
                logger.error("put back could not copy the word: \(error)")
                return .error(PreviewPhase.notCopiedCaption)
            }
        }
        do {
            _ = try paster.paste(
                old,
                context: TakeContext(
                    appBundleID: receipt.bundleID, appName: receipt.appName, focus: read.focus))
            logger.info("put a fixed word back")
            do {
                try store?.recordPutBack()
            } catch {
                logger.error("counting a put back failed: \(error)")
            }
            return .undone
        } catch {
            logger.error("put back could not paste, the word stays on the clipboard: \(error)")
            return .clipboardFallback
        }
    }

    // ADR 0009 D36
    private func remove(_ record: ReplacementRecord) {
        guard let store else { return }
        do {
            try store.removeReplacement(
                spoken: record.replacement.spoken, neverLearn: record.origin == .learned)
            logger.info("removed a rule from its notice")
        } catch {
            logger.error("removing a rule failed: \(error)")
        }
        vocabulary.reload()
        refreshReach()
        present(.removed, takes: [])
    }

    // ADR 0009 D37
    private func setNoticed(_ noticed: Bool, takes: [UUID]) {
        do {
            try store?.setFixOutcomesNoticed(noticed, takes: takes)
            outcomesChanged()
        } catch {
            logger.error("a notice was not noted on its takes: \(error)")
        }
    }

    // ADR 0009 D38
    private func refreshReach() {
        guard let store else {
            reach = []
            return
        }
        Task { [logger] in
            do {
                let records = try await Self.records(in: store)
                reach = Set(
                    records.filter { $0.origin == .learned && $0.feedsMatcher }.map(
                        \.replacement.spoken))
            } catch {
                logger.error("learned rules not read: \(error)")
            }
        }
    }

    private static func record(
        of misfire: FixMisfire, in store: TakeStore
    ) throws
        -> ReplacementRecord?
    {
        record(of: misfire, among: try store.replacementRecords())
    }

    static func record(
        of misfire: FixMisfire, among records: [ReplacementRecord]
    ) -> ReplacementRecord? {
        switch misfire {
        case .replacement(let rule):
            return records.first { $0.replacement.spoken == rule.spoken }
        case .matcher(let term):
            let writing = records.filter { $0.replacement.written == term }
            return writing.first { $0.origin == .learned } ?? writing.first
        }
    }

    private static func heard(in decision: FixDecision) -> String? {
        switch decision {
        case .learn(let heard, _, _), .pending(let heard, _, _): heard
        case .misfire(.replacement(let rule), _): rule.spoken
        case .misfire(.matcher(let term), _): term
        case .reject: nil
        }
    }

    // ADR 0009 D39
    private static func written(in decision: FixDecision) -> String? {
        switch decision {
        case .learn(_, let written, _), .pending(_, let written, _): written
        case .misfire, .reject: nil
        }
    }

    static func describe(_ record: ReplacementRecord) -> String {
        "\(record.replacement.spoken) to \(record.replacement.written), \(origin(of: record))"
    }

    static func origin(of record: ReplacementRecord) -> String {
        let day = record.createdAt.map { ", \(Self.day.string(from: $0))" } ?? ""
        switch record.origin {
        case .typed:
            return "added by you\(day)"
        case .learned:
            let app = record.appName.map { " in \($0)" } ?? ""
            return "learned\(app)\(day)"
        }
    }

    private static let day: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.setLocalizedDateFormatFromTemplate("d MMM")
        return formatter
    }()

    static func putBackReceipt(for typed: String, in result: FieldWatchResult) -> Receipt? {
        guard let range = result.range, !typed.isEmpty else { return nil }
        let region = result.final
        guard let found = region.range(of: typed),
            region.range(of: typed, range: found.upperBound..<region.endIndex) == nil
        else { return nil }
        let end = NSRange(region.startIndex..<found.upperBound, in: region).length
        return Receipt(
            appName: result.appName, bundleID: result.bundleID, text: typed,
            insertedAt: result.pastedAt, anchorCaret: range.lowerBound + end, pid: result.pid)
    }

    @concurrent
    private nonisolated static func weigh(
        _ fix: ObservedFix, in store: TakeStore, with learner: FixLearner
    ) async throws -> [FixCandidate] {
        let vocabulary = try store.vocabulary()
        let knowledge = FixKnowledge(
            typed: vocabulary.typedReplacements, learned: vocabulary.learnedReplacements,
            words: vocabulary.words, snippets: vocabulary.snippets,
            neverLearn: vocabulary.neverLearn, pending: try store.pendingFixes(),
            transcripts: try store.heardTranscripts())
        return learner.decide(fix, knowing: knowledge)
    }

    @concurrent
    private nonisolated static func recordFirings(
        _ spoken: [String], in store: TakeStore
    )
        async throws
    {
        try store.recordFirings(spoken: spoken)
    }

    @concurrent
    private nonisolated static func records(
        in store: TakeStore
    ) async throws
        -> [ReplacementRecord]
    {
        try store.replacementRecords()
    }
}
