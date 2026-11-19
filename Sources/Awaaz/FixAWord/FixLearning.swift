import AppKit
import AwaazContext
import AwaazCore
import AwaazInsert
import AwaazStore
import AwaazWriting
import Foundation
import os

/// Learning from fixes, the app's side: watches each paste with the
/// field watcher, weighs what the person changed in it with `FixLearner`, saves what that teaches,
/// and says so in the pill with a notice they can undo. The coordinator owns it and tells it when
/// a take starts, pastes and is stored. Everything runs on the main actor but the weighing, which
/// reads the store and replays a candidate rule over every past take.
final class FixLearning {
    /// What learning needs to know of a take it watches, kept in memory until its watch reports
    /// or newer takes push it out. Only the words the person swapped outlive it.
    struct PastedTake {
        /// What the take pasted and where each part of it came from.
        let shaped: ShapedText
        /// The language it was heard in.
        let locale: Locale
        /// Whether its words came from the live recognizer's fallback engine.
        let fromFallback: Bool
        /// Whether a rewrite or the writer changed the shaped text before it was pasted.
        let fromWritingMode: Bool
    }

    /// A word learned from one change, with what its notice and its undo need.
    struct LearnedChange: Equatable {
        /// What a change saved: a rule, by its spoken side as it was saved, or a dictionary word,
        /// with the words it was heard as when every pasted word went in as heard.
        enum Saved: Equatable {
            case rule(spoken: String)
            case word(String, heard: String?)
        }

        let saved: Saved
        /// The words that were pasted, and what the person wrote over them.
        let pasted: String
        let typed: String
        /// Where the typed words were left in the field, for Put back; nil when unknown.
        let putBack: Receipt?
    }

    /// How many recent takes are kept for their watches.
    static let rememberedTakes = 8
    /// How long after its message was sent, in seconds, a notice may still show; after that its
    /// words are learned quietly.
    static let freshFor: TimeInterval = 10
    /// After this many notices within `quietWindow` seconds, learning goes quiet for all but a
    /// learned rule, which still counts toward it.
    static let noticesBeforeQuiet = 3
    static let quietWindow: TimeInterval = 10 * 60
    /// How many times the person may change a learned rule's output back before it is removed
    /// without asking.
    static let revertsBeforeRemoval = 2
    /// How often a queued notice looks for a free pill.
    static let queueTick: Duration = .milliseconds(100)
    /// Set once the first notice ever has shown, so its one-time lines never show again.
    static let firstNoticeKey = "learn.firstNoticeShown"

    /// What a notice waiting for the pill is about.
    private enum Subject {
        /// Words were added from the message's fixes.
        case added([LearnedChange])
        /// The person corrected what this rule wrote.
        case misfire(ReplacementRecord)
    }

    /// The notice for one message, dictated in one take or several: gathered from the result of
    /// every take in it, then waiting for the pill.
    private struct Queued {
        let message: UUID
        /// Every take whose watch ended with the message, whether it taught anything or not.
        var takes: [UUID] = []
        var bundleID: String?
        /// When the message was sent, or its watches ended some other way.
        var endedAt: Date
        /// The words its fixes added, by take, since the takes are weighed side by side.
        var added: [UUID: [LearnedChange]] = [:]
        /// The rule in question in each take, which the notice asks about only when no rule was
        /// learned.
        var misfires: [UUID: ReplacementRecord] = [:]
        /// How many of its results are still being weighed.
        var weighing = 0
        /// Whether it has shown, and was put back in the queue when a take started over it.
        var hasShown = false
        /// Whether it carries the one-time lines.
        var firstEver = false

        /// The words added, in the order they were said.
        var words: [LearnedChange] {
            takes.flatMap { added[$0] ?? [] }
        }

        /// Whether a fix in it learned a rule, which no other notice counts against.
        var learnedARule: Bool {
            words.contains {
                if case .rule = $0.saved { true } else { false }
            }
        }

        /// The notices it makes, in order: the rule in question, then the words added beside
        /// it, so neither hides the other. A word added beside a rule in question once went
        /// unsaid ("5TRAN", 2026-11-16). One notice when it has only one of them, or learned a
        /// rule, which its added notice says.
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

        /// The words added in the order they were said, or else the first take's rule in
        /// question. Dictionary words alone never hide a rule in question.
        var subject: Subject? {
            let words = words
            if !learnedARule, let misfire = takes.lazy.compactMap({ misfires[$0] }).first {
                return .misfire(misfire)
            }
            return words.isEmpty ? nil : .added(words)
        }
    }

    /// What the button, or Control Option Z, does on the notice on screen.
    private enum Step {
        /// Undo the words the notice added.
        case undo([LearnedChange])
        /// Swap the typed word back for the pasted one where it still is.
        case putBack(Receipt, old: String)
        /// Remove the rule whose output the person corrected.
        case remove(ReplacementRecord)
    }

    /// The notice on screen with a button, and what it belongs to.
    private struct Shown {
        let notice: PreviewNotice
        /// The takes it covers: it owns Control Option Z while one of them is the newest paste.
        let takes: [UUID]
        let step: Step
        /// The queued notice it shows, queued again when a take starts over it; nil for the
        /// pills after an undo.
        let source: Queued?
    }

    /// Whether learning is on; off stops the watcher, so nothing reads a field after a paste.
    var isOn = false {
        didSet {
            guard isOn != oldValue, !isOn else { return }
            stop()
            logger.info("learning from fixes is off, the field watcher stopped")
        }
    }
    /// The history store once it is open; nothing is learned before it is.
    var store: TakeStore? {
        didSet { refreshReach() }
    }
    /// Whether a take is in flight; the coordinator answers it.
    var isTakeRunning: () -> Bool = { false }
    /// The take whose paste is the newest; the coordinator answers it.
    var latestPaste: () -> UUID? = { nil }
    /// Called once what a fix did is stored, or a notice said it after all, so the Takes line
    /// shows it; the coordinator reads the takes again.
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
    private let focus: () -> FocusSnapshot?
    private let defaults: UserDefaults
    private var watcher: (any FieldWatching)?
    private var takes: [(id: UUID, take: PastedTake)] = []
    /// The spoken sides of the learned rules the dictionary matcher may use.
    private var reach: Set<String> = []
    /// The messages that had a notice, newest last: one notice per message.
    private var noticed: [UUID] = []
    /// When each recent notice showed.
    private var noticeTimes: [Date] = []
    /// The notices of messages whose results are still being weighed, by message.
    private var gathering: [UUID: Queued] = [:]
    /// The notices waiting for the pill, oldest first.
    private var queued: [Queued] = []
    private var queueTask: Task<Void, Never>?
    private var shown: Shown?
    private let logger = Logger.learn
    /// What the queue's tick sleeps on: the coordinator's clock.
    private let clock: any Clock<Duration>

    /// `writes` is what the paster and the undoer were made with, so the watcher made here hears
    /// Awaaz's own writes; `paster`, `undoer` and `fieldEditor` serve Put back.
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

    // MARK: Takes

    /// The replacements the dictionary matcher may use: every typed one, and every learned one
    /// the person has not changed back (`ReplacementRecord.feedsMatcher`).
    func matcherReplacements(_ vocabulary: Vocabulary) -> [Replacement] {
        let learned = vocabulary.learnedReplacements.filter { reach.contains($0.spoken) }
        return vocabulary.typedReplacements + learned
    }

    /// The next take's hotkey went down: the watches read their regions before its paste lands,
    /// and a notice on screen makes way, queued to show again once the take is done.
    func takeWillStart() {
        watcher?.takeWillStart()
        if let shown, preview.phase == .notice(shown.notice), let source = shown.source {
            logger.info(
                "notice for message \(source.message, privacy: .public) waits: a take started")
            queued.insert(source, at: 0)
            showWhenFree()
        }
        shown = nil
    }

    /// A take pasted: its paste is watched when learning is on and the take could teach at all,
    /// in English, heard live and pasted as shaped.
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

    /// Counts a firing of every rule that changed a stored take's text, a rule whose word the
    /// matcher wrote for it included.
    func recordFirings(in shaped: ShapedText) {
        guard let store else { return }
        var spoken: [String] = []
        // The rules the matcher was given, typed ones too, so any of them it wrote counts.
        let matcherRules = matcherReplacements(vocabulary.vocabulary)
        for span in shaped.spans {
            let fired: String?
            switch span.origin {
            case .replacement(let rule):
                fired = rule.spoken
            case .matcher(let term):
                // A rule whose two sides sound alike, as a learned rule's always do, usually has
                // its word written by the matcher, which runs first and knows the written side,
                // before the rule can: that is the rule firing all the same.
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

    /// The rule the matcher wrote `term` for over the heard words: the one whose spoken side is
    /// what was heard, or is with a possessive "'s" aside, or else the one rule that writes
    /// `term` when no dictionary word of its own does, since the matcher then knew `term` only
    /// from that rule. It also writes a near miss of the heard words, so the spoken side need not
    /// match; a near miss of two rules writing the same word is neither's, and a word only
    /// recased, heard as it is written, is no rule's.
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

    /// Ends every watch and stops the watcher thread; a later paste with learning on starts a
    /// new one. The app calls it at quit.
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

    // MARK: Learning

    /// One watch's result: an edit the person made alone is weighed, off the main actor, and
    /// acted on; anything else is forgotten with the take. The watcher hands over the results of
    /// one message back to back, so all of them are gathered before the first is weighed, and
    /// the message's one notice is queued once the last is.
    func watched(_ result: FieldWatchResult) {
        let message = result.message
        var gathered =
            gathering[message]
            ?? Queued(message: message, bundleID: result.bundleID, endedAt: result.endedAt)
        gathered.takes.append(result.take)
        gathered.endedAt = max(gathered.endedAt, result.endedAt)
        gathered.weighing += 1
        gathering[message] = gathered
        Task {
            await learn(from: result)
            settle(message)
        }
    }

    /// Weighs one result and saves what it teaches into its message's notice.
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
        // Dev only, to trace a wrong or missed learn on the developer's Mac: the region before and
        // after, as the watcher read it. Awaaz never logs field text.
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

    /// One of the message's results is done with; once the last is, the message's notice is
    /// queued, when it has anything to say.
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

    /// Saves what the candidates teach: a rule, a pending fix, a revert against a rule, or a
    /// dictionary word, and what the take's line says of it; then adds to the message's notice,
    /// the words added before a rule in question.
    private func act(on candidates: [FixCandidate], fix: ObservedFix, result: FieldWatchResult) {
        guard let store else { return }
        var added: [LearnedChange] = []
        var misfired: ReplacementRecord?
        var changed = false
        // The model reloads only after the loop, so a word fixed twice in one edit is added once.
        var words = Set(vocabulary.vocabulary.words)
        // The spoken sides of the rules this edit changed back.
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
                    // Common words wait for more fixes than most; until then the take's line
                    // says so, as it did when they never taught.
                    if reason == .needsRepeatedFix { try keep(.everydayWords) }
                case .misfire(let misfire, _):
                    // One edit that changes a rule's words back in two places is one revert:
                    // counted twice, a single take removed the rule.
                    guard let record = try Self.record(of: misfire, in: store),
                        !reverted.contains(record.replacement.spoken)
                    else { break }
                    let reverts = try store.recordRevert(spoken: record.replacement.spoken)
                    // Only once it is counted: a failed write leaves the next place to count it.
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
                    // Said in the pill with Undo, as a learned rule is: a word added unseen
                    // ("abaz", 2026-11-04) kept a mishearing in every take after it.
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
                    // The take's line keeps every added word, so one the notice never showed
                    // ("5TRAN", 2026-11-16) can still be found and undone.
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

    /// Logs a candidate's decision code. The Dev build names the heard and written words, so a
    /// wrong learn or a missed one can be traced with `log show`; Awaaz keeps them private. A
    /// decision about the whole edit carries the whole region, which is the field's text, and is
    /// logged by its code alone.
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

    // MARK: The notice

    /// Waits for the pill: one notice per message, and none once three have shown in ten
    /// minutes, unless it learned a rule.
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

    /// Starts, or starts over, the wait for the pill.
    private func showWhenFree() {
        queueTask?.cancel()
        queueTask = Task { await waitForThePill() }
    }

    /// Shows the queued notices one at a time, each once no take is running and the pill is
    /// idle, while its message was sent under ten seconds ago and its app is still in front;
    /// otherwise its words are learned quietly. A take running meanwhile only delays it.
    private func waitForThePill() async {
        while let next = queued.first, !Task.isCancelled {
            guard Date.now.timeIntervalSince(next.endedAt) < Self.freshFor,
                let bundleID = next.bundleID, frontmostBundleID() == bundleID
            else {
                logger.info(
                    "message \(next.message, privacy: .public) learned quietly: it was sent too long ago or its app is not in front"
                )
                queued.removeFirst()
                // Shown, then put back by a take and never shown again: the line says it.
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

    /// Puts `notice` in the pill; with `step`, its button and Control Option Z take that step.
    /// `source` is the queued notice it shows, if it shows one.
    private func present(
        _ notice: PreviewNotice, takes: [UUID], step: Step? = nil, source: Queued? = nil
    ) {
        let notice = notice.forVoiceOver(NSWorkspace.shared.isVoiceOverEnabled)
        shown = step.map { Shown(notice: notice, takes: takes, step: $0, source: source) }
        preview.noticeAction = step == nil ? nil : { [weak self] in self?.tapped(notice) }
        preview.showAlone(.notice(notice))
    }

    /// Control Option Z: the notice on screen takes it only when no paste is newer than the
    /// takes it covers, and its step is an undo or a put back, never a removal. Returns whether
    /// it did, so Undo Last Take runs otherwise.
    func undoKeyPressed() -> Bool {
        guard let shown, preview.phase == .notice(shown.notice), let latest = latestPaste(),
            shown.takes.contains(latest)
        else { return false }
        switch shown.step {
        case .undo, .putBack:
            take(shown)
            return true
        case .remove:
            return false
        }
    }

    private func tapped(_ notice: PreviewNotice) {
        guard let shown, shown.notice == notice, preview.phase == .notice(notice) else { return }
        take(shown)
    }

    private func take(_ shown: Shown) {
        self.shown = nil
        switch shown.step {
        case .undo(let changes):
            undo(changes, takes: shown.takes)
        case .putBack(let receipt, let old):
            putBack(receipt, old: old)
        case .remove(let record):
            remove(record)
        }
    }

    /// Undo on the notice: removes each rule and dictionary word it added and puts back any
    /// learned rule one replaced; the store adds the pair to never learn on its second undo.
    /// The text is left alone; Put back is offered when the fixed word is provably still where
    /// it was.
    private func undo(_ changes: [LearnedChange], takes: [UUID]) {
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
        } else if changes.count == 1, let change = changes.first, let receipt = change.putBack,
            canPutBack(receipt)
        {
            present(
                .removed(puttingBack: change.pasted), takes: takes,
                step: .putBack(receipt, old: change.pasted))
        } else {
            present(.removed, takes: takes)
        }
    }

    /// Undo on a take's line, for a word learned with no notice: the notice's Undo for that one
    /// word, which puts back any learned rule it replaced and on a second undo of the pair never
    /// learns it. No pill follows; the line goes with the word.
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

    /// Whether the typed word is provably where the person left it, in the app in front: the
    /// Undo Last Take rule.
    private func canPutBack(_ receipt: Receipt) -> Bool {
        let decision = UndoPolicy.decide(
            receipt: receipt, frontmostBundleID: fieldEditor.frontmostBundleID(),
            field: fieldEditor.focusedField())
        if case .delete = decision { return true }
        return false
    }

    /// Put back: deletes the typed word through the undo's checks, then pastes the old one in
    /// its place, and ends on the Undo Last Take pill.
    private func putBack(_ receipt: Receipt, old: String) {
        let outcome = undoer.undo(receipt)
        guard outcome == .undone else {
            logger.notice("put back refused")
            preview.showAlone(PreviewPhase.afterUndo(outcome))
            return
        }
        do {
            _ = try paster.paste(
                old,
                context: TakeContext(
                    appBundleID: receipt.bundleID, appName: receipt.appName, focus: focus()))
            logger.info("put a fixed word back")
            do {
                try store?.recordPutBack()
            } catch {
                logger.error("counting a put back failed: \(error)")
            }
            preview.showAlone(.undone)
        } catch {
            logger.error("put back could not paste, the word stays on the clipboard: \(error)")
            preview.showAlone(.clipboardFallback)
        }
    }

    /// Remove on the notice about a rule, as Remove on the Dictionary page: a learned rule's
    /// pair goes on never learn.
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

    // MARK: Helpers

    /// Notes whether a notice said what the takes' fixes taught, so their lines say it only
    /// when it did not.
    private func setNoticed(_ noticed: Bool, takes: [UUID]) {
        do {
            try store?.setFixOutcomesNoticed(noticed, takes: takes)
            outcomesChanged()
        } catch {
            logger.error("a notice was not noted on its takes: \(error)")
        }
    }

    /// Reads which learned rules feed the matcher, off the main actor.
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

    /// The rule a misfire was against, read from the store.
    private static func record(
        of misfire: FixMisfire, in store: TakeStore
    ) throws
        -> ReplacementRecord?
    {
        record(of: misfire, among: try store.replacementRecords())
    }

    /// The rule a misfire was against, or that wrote a take's word: the replacement itself, or
    /// the one whose written side the matcher wrote, a learned one first. Nil for a plain
    /// dictionary word.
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

    /// The heard side a decision names, when it names one.
    private static func heard(in decision: FixDecision) -> String? {
        switch decision {
        case .learn(let heard, _, _), .pending(let heard, _, _): heard
        case .misfire(.replacement(let rule), _): rule.spoken
        case .misfire(.matcher(let term), _): term
        case .reject: nil
        }
    }

    /// The written side a decision names, when it names one: a fix of common words is learned
    /// with a word beside it, which the typed words alone leave out.
    private static func written(in decision: FixDecision) -> String? {
        switch decision {
        case .learn(_, let written, _), .pending(_, let written, _): written
        case .misfire, .reject: nil
        }
    }

    /// The rule as the notice names it: "Edne to Aedne, learned in Slack, 2 Oct".
    static func describe(_ record: ReplacementRecord) -> String {
        "\(record.replacement.spoken) to \(record.replacement.written), \(origin(of: record))"
    }

    /// Where a rule came from, as the notice and the Takes line name it: "learned in Slack,
    /// 2 Oct" or "added by you, 2 Oct".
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

    /// A receipt for `typed` where the person left it in the region, so Put back can prove it is
    /// still there and swap it. Nil when the region's place is unknown or the words are not in
    /// it exactly once.
    static func putBackReceipt(for typed: String, in result: FieldWatchResult) -> Receipt? {
        guard let range = result.range, !typed.isEmpty else { return nil }
        let region = result.final
        guard let found = region.range(of: typed),
            region.range(of: typed, range: found.upperBound..<region.endIndex) == nil
        else { return nil }
        let end = NSRange(region.startIndex..<found.upperBound, in: region).length
        return Receipt(
            appName: result.appName, bundleID: result.bundleID, text: typed,
            insertedAt: result.pastedAt, anchorCaret: range.lowerBound + end)
    }

    /// What the learner makes of `fix`, weighed against the dictionary and the evidence in the
    /// store.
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
