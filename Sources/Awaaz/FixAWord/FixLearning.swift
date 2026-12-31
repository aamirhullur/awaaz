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

        var isRule: Bool {
            if case .rule = saved { true } else { false }
        }
    }

    static let rememberedTakes = 8
    // ADR 0009 D7
    static let freshFor: TimeInterval = 10
    // ADR 0009 D8
    static let noticesBeforeQuiet = 3
    static let quietWindow: TimeInterval = 10 * 60
    static let revertsBeforeRemoval = 2
    static let firstNoticeKey = "learn.firstNoticeShown"

    private struct Taught {
        // ADR 0009 D10
        var added: [LearnedChange] = []
        // ADR 0009 D11
        var misfire: ReplacementRecord?
    }

    // ADR 0009 D9
    private struct Gathered {
        let bundleID: String?
        var takes: [UUID] = []
        var endedAt: Date
        var taught: [UUID: Taught] = [:]
        var weighing = 0

        // ADR 0009 D13
        var steps: [Step] {
            let words = takes.flatMap { taught[$0]?.added ?? [] }
            var steps: [Step] = []
            // ADR 0009 D14
            if let misfire = takes.lazy.compactMap({ taught[$0]?.misfire }).first,
                !words.contains(where: \.isRule)
            {
                steps.append(.remove(misfire))
            }
            if !words.isEmpty { steps.append(.undo(words)) }
            return steps
        }
    }

    private struct Queued {
        let message: UUID
        let takes: [UUID]
        let bundleID: String?
        let endedAt: Date
        let step: Step
        // ADR 0009 D12
        var firstEver: Bool?
    }

    private enum Step {
        case undo([LearnedChange])
        case putBack(Receipt, old: String)
        case remove(ReplacementRecord)

        var learnedARule: Bool {
            if case .undo(let changes) = self { changes.contains(where: \.isRule) } else { false }
        }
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
    private var gathering: [UUID: Gathered] = [:]
    private var weighs: [UUID: Task<Void, Never>] = [:]
    private var queued: [Queued] = []
    private var shown: Shown?
    private var noticeStep: UUID?
    private let logger = Logger.learn

    // ADR 0009 D17
    init(
        preview: PreviewModel, vocabulary: VocabularyModel, writes: OwnWriteRelay, paster: Paster,
        undoer: Undoer, keys: PersonKeys, parts: TakeCoordinator.Parts
    ) {
        self.preview = preview
        self.vocabulary = vocabulary
        self.writes = writes
        self.paster = paster
        self.undoer = undoer
        fieldEditor = parts.fieldEditor
        learner = FixLearner(spellChecker: parts.spellChecker)
        let watcher = parts.watcher
        makeWatcher = { watcher(keys, $0) }
        let accessibility = parts.accessibility
        frontmostBundleID = { accessibility.frontmostApp()?.bundleID }
        let focus = parts.focus
        self.focus = { focus.snapshot(locatingCaret: false) }
        defaults = parts.defaults
    }

    // ADR 0008 D141
    func textRules(_ vocabulary: Vocabulary) -> TextRules {
        TextRules(vocabulary: vocabulary, reach: reach)
    }

    func matcherReplacements(_ vocabulary: Vocabulary) -> [Replacement] {
        textRules(vocabulary).replacements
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
            let fired: Replacement?
            switch span.origin {
            case .replacement(let rule):
                fired = rule
            case .matcher(let term):
                // ADR 0009 D19
                fired = Self.rule(
                    theMatcherWrote: term, over: shaped.heardText(in: span.heardRange),
                    rules: matcherRules, words: vocabulary.vocabulary.words)
            case .heard, .snippet, .command, .cleanup:
                fired = nil
            }
            if let fired, !spoken.contains(fired.spoken) {
                spoken.append(fired.spoken)
            }
        }
        guard !spoken.isEmpty else { return }
        let learned = Set(vocabulary.vocabulary.learned)
        Task { [logger] in
            do {
                try await store.onQueue { [spoken] store in
                    try store.recordFirings(spoken: spoken)
                }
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
            gathering[message] ?? Gathered(bundleID: result.bundleID, endedAt: result.endedAt)
        gathered.takes.append(result.take)
        gathered.endedAt = max(gathered.endedAt, result.endedAt)
        gathered.weighing += 1
        gathering[message] = gathered
        let weigh = UUID()
        weighs[weigh] = Task {
            settle(result, taught: await learn(from: result))
            weighs[weigh] = nil
        }
    }

    func weighed() async {
        while let weigh = weighs.values.first {
            await weigh.value
        }
    }

    private func learn(from result: FieldWatchResult) async -> Taught {
        guard let index = takes.firstIndex(where: { $0.id == result.take }) else { return Taught() }
        let take = takes.remove(at: index).take
        guard isOn, let store, result.isEdited, result.isAllUser else {
            logger.info(
                "take \(result.take, privacy: .public) teaches nothing: edited \(result.isEdited), only by the person \(result.isAllUser)"
            )
            return Taught()
        }
        // ADR 0009 D22
        if AppFlavor.current == .dev {
            logger.notice(
                "take \(result.take, privacy: .public) in \(result.appName ?? "?", privacy: .public) ended \(String(describing: result.ending), privacy: .public): before [\(result.pasted, privacy: .public)] after [\(result.final, privacy: .public)]"
            )
        }
        let fix = ObservedFix(
            before: result.pasted, after: result.final, shaped: take.shaped, takeID: result.take,
            locale: take.locale)
        do {
            let candidates = try await Self.weigh(fix, in: store, with: learner)
            return act(on: candidates, fix: fix, result: result)
        } catch {
            logger.error("fix on take \(result.take, privacy: .public) not weighed: \(error)")
            return Taught()
        }
    }

    private func settle(_ result: FieldWatchResult, taught: Taught) {
        guard var gathered = gathering[result.message] else { return }
        gathered.taught[result.take] = taught
        gathered.weighing -= 1
        gathering[result.message] = gathered.weighing == 0 ? nil : gathered
        guard gathered.weighing == 0 else { return }
        for step in gathered.steps {
            queue(
                Queued(
                    message: result.message, takes: gathered.takes, bundleID: gathered.bundleID,
                    endedAt: gathered.endedAt, step: step))
        }
        showWhenFree()
    }

    // ADR 0009 D23
    private func act(
        on candidates: [FixCandidate], fix: ObservedFix, result: FieldWatchResult
    ) -> Taught {
        guard let store else { return Taught() }
        var taught = Taught()
        var changed = false
        // ADR 0009 D24
        var words = Set(vocabulary.vocabulary.words)
        var reverted: Set<String> = []
        var kept = false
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
                kept = true
            }
            func add(_ saved: LearnedChange.Saved) {
                changed = true
                taught.added.append(
                    LearnedChange(
                        saved: saved, pasted: candidate.pasted, typed: candidate.typed,
                        putBack: Self.putBackReceipt(for: candidate.typed, in: result)))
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
                        add(.rule(spoken: heard))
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
                    guard
                        let record = Self.record(
                            of: misfire, among: try store.replacementRecords()),
                        !reverted.contains(record.replacement.spoken)
                    else { break }
                    let rule = record.replacement
                    let reverts = try store.recordRevert(spoken: rule.spoken)
                    // ADR 0009 D27
                    reverted.insert(rule.spoken)
                    if record.origin == .learned, reverts >= Self.revertsBeforeRemoval {
                        try store.removeReplacement(spoken: rule.spoken, neverLearn: false)
                        changed = true
                        logger.notice(
                            "take \(result.take, privacy: .public): a learned rule changed back \(reverts) times, removed"
                        )
                        try keep(
                            .ruleRemoved, spoken: rule.spoken, written: rule.written,
                            reverts: reverts)
                    } else {
                        taught.misfire = taught.misfire ?? record
                    }
                case .reject(.addWrittenAsWord(let word, let cause)):
                    // ADR 0009 D28
                    if words.insert(word).inserted {
                        try store.learnWord(
                            word, heard: candidate.heard, appBundleID: result.bundleID,
                            appName: result.appName, takeID: result.take)
                        add(.word(word, heard: candidate.heard))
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
        if changed { reloadRules() }
        if kept { outcomesChanged() }
        return taught
    }

    // ADR 0009 D30
    private func log(_ candidate: FixCandidate, of fix: ObservedFix) {
        let take = fix.takeID
        let code = candidate.decision.code
        guard candidate.pasted != fix.before else {
            logger.notice("fix on take \(take, privacy: .public): \(code, privacy: .public)")
            return
        }
        let words = Self.words(in: candidate.decision)
        let heard = words.heard ?? candidate.pasted
        let written = words.written ?? candidate.typed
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
        guard notice.step.learnedARule || noticeTimes.count < Self.noticesBeforeQuiet else {
            logger.info(
                "message \(notice.message, privacy: .public) learned quietly: notices are quiet")
            return
        }
        queued.append(notice)
    }

    // ADR 0009 D31
    func showWhenFree() {
        // ADR 0011 D389
        Task { [weak self] in self?.showQueued() }
    }

    private func showQueued() {
        while let next = queued.first {
            guard Date.now.timeIntervalSince(next.endedAt) < Self.freshFor,
                let bundleID = next.bundleID, frontmostBundleID() == bundleID
            else {
                logger.info(
                    "message \(next.message, privacy: .public) learned quietly: it was sent too long ago or its app is not in front"
                )
                queued.removeFirst()
                // ADR 0009 D32
                if next.firstEver != nil { setNoticed(false, takes: next.takes) }
                continue
            }
            guard !isTakeRunning(), preview.phase == .idle else { return }
            queued.removeFirst()
            show(next)
        }
    }

    private func show(_ queued: Queued) {
        var queued = queued
        let firstEver = queued.firstEver ?? !defaults.bool(forKey: Self.firstNoticeKey)
        if queued.firstEver == nil {
            noticed.append(queued.message)
            if noticed.count > Self.rememberedTakes { noticed.removeFirst() }
            noticeTimes.append(.now)
            queued.firstEver = firstEver
        }
        let notice: PreviewNotice
        switch queued.step {
        case .undo(let changes):
            defaults.set(true, forKey: Self.firstNoticeKey)
            setNoticed(true, takes: queued.takes)
            notice = .added(
                changes.map { PreviewNotice.Change(old: $0.pasted, new: $0.typed) },
                ownsKeys: latestPaste().map(queued.takes.contains) ?? false, firstEver: firstEver)
        case .remove(let record):
            notice = .misfire(written: record.replacement.written, rule: Self.describe(record))
        case .putBack: return
        }
        present(notice, step: queued.step, takes: queued.takes, source: queued)
    }

    private func present(
        _ notice: PreviewNotice, step: Step? = nil, takes: [UUID] = [], source: Queued? = nil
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
        if case .remove = shown.step { return false }
        await take(shown)
        return true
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
        guard store != nil else { return }
        var ruleBack: (heard: String, written: String)?
        let undone = undo(changes.map(\.saved))
        for (change, result) in zip(changes, undone) {
            if let restored = result.restored, ruleBack == nil {
                ruleBack = (change.pasted, restored.written)
            }
        }
        reloadRules()
        if undone.contains(where: \.neverLearn) { return present(.undoneTwice) }
        if let ruleBack {
            return present(.ruleBack(heard: ruleBack.heard, written: ruleBack.written))
        }
        guard changes.count == 1, let receipt = changes[0].putBack else {
            return present(.removed)
        }
        let putsBack = await canPutBack(receipt)
        // ADR 0005 D253
        guard noticeStep == step else {
            logger.info("removed notice not shown: a newer take started")
            return
        }
        guard putsBack else { return present(.removed) }
        let old = changes[0].pasted
        present(.removed(puttingBack: old), step: .putBack(receipt, old: old), takes: takes)
    }

    private func undo(
        _ all: [LearnedChange.Saved]
    ) -> [(restored: Replacement?, neverLearn: Bool)] {
        guard let store else { return [] }
        var undone: [(restored: Replacement?, neverLearn: Bool)] = []
        for saved in all {
            var restored: Replacement?
            var neverLearn = false
            defer { undone.append((restored, neverLearn)) }
            do {
                switch saved {
                case .rule(let spoken):
                    guard
                        case .undone(_, let before, let twice) = try store.undoLearned(
                            spoken: spoken)
                    else { continue }
                    (restored, neverLearn) = (before, twice)
                case .word(let word, heard: nil):
                    try store.removeWord(word)
                case .word(let word, let heard?):
                    neverLearn = try store.undoAddedWord(word, heard: heard)
                }
                logger.info(
                    "undid a learned fix\(restored == nil ? "" : ", the one before is back", privacy: .public)\(neverLearn ? ", never learn" : "", privacy: .public)"
                )
            } catch {
                logger.error("undo of a learned fix failed: \(error)")
            }
        }
        return undone
    }

    // ADR 0009 D35
    func undoLearned(spoken: String) {
        guard store != nil else { return }
        _ = undo([.rule(spoken: spoken)])
        reloadRules()
    }

    private func reloadRules() {
        vocabulary.reload()
        refreshReach()
    }

    private func canPutBack(_ receipt: Receipt) async -> Bool {
        let field = await fieldEditor.focusedField(for: receipt)
        let decision = UndoPolicy.decide(
            receipt: receipt, frontmostBundleID: fieldEditor.frontmostBundleID(), field: field)
        return if case .delete = decision { true } else { false }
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
        let read = await AccessibilityRequests.askFocused(deleted.pid) {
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
        reloadRules()
        present(.removed)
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
                let records = try await store.onQueue { store in try store.replacementRecords() }
                reach = TextRules.reach(records)
            } catch {
                logger.error("learned rules not read: \(error)")
            }
        }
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

    // ADR 0009 D39
    private static func words(in decision: FixDecision) -> (heard: String?, written: String?) {
        switch decision {
        case .learn(let heard, let written, _), .pending(let heard, let written, _):
            (heard, written)
        case .misfire(.replacement(let rule), _): (rule.spoken, nil)
        case .misfire(.matcher(let term), _): (term, nil)
        case .reject: (nil, nil)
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
        // ADR 0012 D75
        try await store.onQueue { store in
            let vocabulary = try store.vocabulary()
            let knowledge = FixKnowledge(
                typed: vocabulary.typedReplacements, learned: vocabulary.learnedReplacements,
                words: vocabulary.words, snippets: vocabulary.snippets,
                neverLearn: vocabulary.neverLearn, pending: try store.pendingFixes())
            return try learner.decide(fix, knowing: knowledge) {
                try store.heardTranscripts(holding: $0)
            }
        }
    }
}
