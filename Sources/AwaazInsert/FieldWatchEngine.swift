import AwaazCore
import Foundation
import os

/// The field watcher's logic, confined to the watcher's thread: reads each paste back, follows
/// the pasted region through edits, and reports what it became once the person is done with it.
/// An element holds a watch for every take pasted into it, the parts of one message dictated in
/// several takes, and they end together, each with its own result. Every read goes through
/// `FieldWatchSystem` and `WatchableField`, so tests drive it with a fake field and a fake clock,
/// one step at a time.
final class FieldWatchEngine {
    /// Fields longer than this, in UTF-16 units, are never watched, as the context capture caps
    /// the field text it carries.
    static let lengthCap = 20000
    /// How much text on each side of the region is read and kept.
    static let margin = 64
    /// A field this short holding only whitespace counts as emptied: an empty ProseMirror or
    /// tiptap composer (T3 Code, 2026-10-04) reports a lone line break, never no text.
    static let blankLength = 2
    /// How long the read-back waits for the paste to show up when no value change arrives.
    static let readBackWait = 0.5
    /// How long a watch lasts without an edit while its element has focus.
    static let idleTimeout = 15.0
    /// The longest a watch lasts, however busy the field.
    static let longest = 300.0
    /// How long the region must be unchanged before a time out judges it.
    static let stableFor = 2.0
    /// An edit counts as the person's only with a key or mouse down this recent.
    static let inputWindow = 1.0
    /// How long after Awaaz announces a write the field's changes are taken as that write.
    static let ownWriteWindow = 1.0
    /// Input this close to Awaaz's own write is that write's synthesized key stroke.
    static let ownInputSlack = 0.05
    /// Reads that fail in a row before the watch gives up, about two seconds of polling.
    static let failedReadLimit = 8
    /// Web class names that mark a terminal or a code editor, which expose only a slice of their
    /// text or none of it: xterm.js, Monaco and CodeMirror.
    static let unwatchedClasses: Set<String> = [
        "xterm", "xterm-helper-textarea", "monaco-editor", "inputarea", "native-edit-context",
        "CodeMirror", "cm-editor", "cm-content",
    ]

    /// Why a watch ended. The first four come with a result.
    enum Stop: String {
        case fieldEmptied
        case elementDestroyed
        case nextTake
        case timedOut
        case secure
        case tooLong
        case invalid
        case unreadable
        case straddled
        case undoneInApp
        case ownWrite
        case lostTrack
        case appQuit
        case systemAsleep
        case composing
        case unstable
        case staleRead
        case stopped

        var ending: FieldWatchResult.Ending? {
            switch self {
            case .fieldEmptied: .fieldEmptied
            case .elementDestroyed: .elementDestroyed
            case .nextTake: .nextTake
            case .timedOut: .timedOut
            default: nil
            }
        }
    }

    /// What prompted a fresh read of a watched field.
    private enum Trigger {
        case notification
        case poll
        case resume
        case final
    }

    /// A paste waiting to be read back.
    private struct Pending {
        var take: UUID
        var receipt: Receipt
        var field: any WatchableField
        var began: Double
        var deadline: Double
        var notifying: Bool
    }

    /// One pasted region being followed.
    private struct Watch {
        var id: Int
        var take: UUID
        /// Shared by every watch in the same element: the takes of one message.
        var message: UUID
        var field: any WatchableField
        var bundleID: String?
        var appName: String?
        var pastedAt: Date
        var pasted: String
        var began: Double
        var region: WatchedRegion
        var window: FieldWindow
        var notifying: Bool
        var heardValueChange = false
        var isTouchedByOther = false
        var isFocused = true
        var isSuspended = false
        var lastActivity: Double
        var lastEdit: Double?
        var keyDownsAtRead: UInt32
        var failedReads = 0
        var ownWriteUntil = -Double.infinity

        var pid: pid_t {
            field.pid
        }

        /// The region's last-known text, cut from the window.
        var text: String {
            let lower = region.range.lowerBound - window.start
            let upper = region.range.upperBound - window.start
            guard lower >= 0, upper <= window.units.count, lower <= upper else { return "" }
            return String(decoding: window.units[lower..<upper], as: UTF16.self)
        }
    }

    let system: any FieldWatchSystem
    private let clock: any InputClock
    private let deliver: (FieldWatchResult) -> Void
    private var pending: [Pending] = []
    private var watches: [Watch] = []
    private var nextID = 0
    private var lastOwnInput = -Double.infinity

    /// An engine over the given seams; `deliver` gets each result on the engine's thread.
    init(
        system: any FieldWatchSystem, clock: any InputClock,
        deliver: @escaping (FieldWatchResult) -> Void
    ) {
        self.system = system
        self.clock = clock
        self.deliver = deliver
    }

    /// Whether nothing is being read back or watched, so the poll can rest.
    var isIdle: Bool {
        pending.isEmpty && watches.isEmpty
    }

    /// How many regions are being watched.
    var watchCount: Int {
        watches.count
    }

    /// How many pastes wait to be read back.
    var pendingCount: Int {
        pending.count
    }

    // MARK: Commands

    /// Starts on a paste that just landed at `time`: holds the focused element now and reads it
    /// back once the field reports a change, or after half a second. Terminals, code editors,
    /// secure fields and another app's element are never watched.
    func begin(_ receipt: Receipt, take: UUID, at time: Double) {
        ownWrite(pid: receipt.pid, at: time)
        guard !receipt.text.isEmpty else { return }
        if Self.isTerminal(receipt.bundleID) {
            Log.watch.debug("not watching take \(take, privacy: .public): a terminal")
            return
        }
        guard let field = system.focusedField() else {
            Log.watch.debug("not watching take \(take, privacy: .public): nothing focused")
            return
        }
        guard receipt.pid == nil || receipt.pid == field.pid, !field.isSecure() else {
            Log.watch.debug("not watching take \(take, privacy: .public): another or secure field")
            return
        }
        guard Self.unwatchedClasses.isDisjoint(with: field.classNames()) else {
            Log.watch.debug("not watching take \(take, privacy: .public): a terminal or editor")
            return
        }
        let notifying = system.observe(field)
        pending.append(
            Pending(
                take: take, receipt: receipt, field: field, began: time,
                deadline: time + Self.readBackWait, notifying: notifying))
    }

    /// The next take's hotkey went down: every focused watch gets a last read before that take's
    /// paste lands. The watches in the focused element go on, since the take is one more part of
    /// the same message; those in any other element end, as do read-backs waiting there.
    func takeWillStart() {
        let focused = system.focusedField()
        func isHere(_ field: any WatchableField) -> Bool {
            focused.map(field.isSame(as:)) ?? false
        }
        for item in pending where !isHere(item.field) {
            system.unobserve(item.field)
        }
        pending.removeAll { !isHere($0.field) }
        for id in watches.map(\.id) {
            if let watch = watch(id), !watch.isSuspended, watch.isFocused {
                refresh(id, .final)
            }
            if let watch = watch(id), !isHere(watch.field) {
                end(id, .nextTake)
            }
        }
    }

    /// Awaaz is about to write into process `pid`'s focused element, or some element when nil.
    /// For a moment that field's changes are taken as Awaaz's: one beside a region moves it, as
    /// the next take's paste after an earlier one does, and one inside or across it ends it
    /// without a result.
    func ownWrite(pid: pid_t?, at time: Double) {
        lastOwnInput = max(lastOwnInput, time)
        for index in watches.indices where pid == nil || watches[index].pid == pid {
            watches[index].ownWriteUntil = time + Self.ownWriteWindow
        }
    }

    /// Ends everything without a result: sleep, a locked screen, another user, or stopping.
    func endAll(_ stop: Stop) {
        for item in pending {
            system.unobserve(item.field)
        }
        pending.removeAll()
        for id in watches.map(\.id) {
            end(id, stop)
        }
    }

    /// Process `pid` quit: its watches end without a result.
    func appTerminated(_ pid: pid_t) {
        for item in pending where item.field.pid == pid {
            system.unobserve(item.field)
        }
        pending.removeAll { $0.field.pid == pid }
        for watch in watches where watch.pid == pid {
            end(watch.id, .appQuit)
        }
    }

    // MARK: Events

    /// One notification from the system.
    func handle(_ event: FieldEvent) {
        switch event {
        case .valueChanged(let field):
            if let index = pending.firstIndex(where: { $0.field.isSame(as: field) }) {
                completeReadBack(at: index, final: false)
            }
            for id in ids(of: field) {
                update(id) { $0.heardValueChange = true }
                refresh(id, .notification)
            }
        case .selectionChanged(let field):
            for id in ids(of: field) {
                refresh(id, .notification)
            }
        case .destroyed(let field):
            for item in pending where item.field.isSame(as: field) {
                system.unobserve(item.field)
            }
            pending.removeAll { $0.field.isSame(as: field) }
            for id in ids(of: field) {
                end(id, .elementDestroyed)
            }
        case .focusChanged(let pid), .appActivated(let pid):
            for watch in watches where watch.pid == pid {
                let focused = watch.field.isFocused()
                update(watch.id) { $0.isFocused = focused }
                if focused, watch.isSuspended {
                    resume(watch.id)
                }
            }
        case .appDeactivated(let pid):
            for watch in watches where watch.pid == pid {
                suspend(watch.id)
            }
        }
    }

    /// The 250 ms poll: finishes read-backs whose wait is over, follows focus and edits in apps
    /// that send nothing, and times watches out, an element's all together.
    func tick() {
        let now = clock.now
        while let index = pending.firstIndex(where: { now >= $0.deadline }) {
            completeReadBack(at: index, final: true)
        }
        let frontmost = watches.isEmpty ? nil : system.frontmostPID()
        for ids in elements() {
            for id in ids {
                guard let watch = watch(id) else { continue }
                let focused = frontmost == watch.pid && watch.field.isFocused()
                if watch.isSuspended {
                    if focused {
                        resume(id)
                    }
                    continue
                }
                if frontmost != watch.pid {
                    suspend(id)
                    continue
                }
                update(id) { $0.isFocused = focused }
                refresh(id, .poll)
            }
            timeOut(ids, now: now)
        }
    }

    /// Ends an element's watches together: five minutes after the first of them began, or once
    /// the element has gone a while without a change and every region in it is quiet. At the
    /// limit each ends as its own region stands, so one still changing or being composed has no
    /// result.
    private func timeOut(_ ids: [Int], now: Double) {
        let group = ids.compactMap(watch)
        guard let first = group.first, let oldest = group.map(\.began).min() else { return }
        func isQuiet(_ watch: Watch) -> Bool {
            now - (watch.lastEdit ?? watch.began) >= Self.stableFor
        }
        if now - oldest >= Self.longest {
            for watch in group {
                if watch.isSuspended {
                    end(watch.id, .timedOut)
                } else if !isQuiet(watch) {
                    end(watch.id, .unstable)
                } else {
                    end(watch.id, watch.field.isComposing() ? .composing : .timedOut)
                }
            }
            return
        }
        guard !group.contains(where: \.isSuspended),
            let active = group.map(\.lastActivity).max(), now - active >= Self.idleTimeout,
            group.allSatisfy(isQuiet), !first.field.isComposing()
        else { return }
        for watch in group {
            end(watch.id, .timedOut)
        }
    }

    // MARK: Read-back

    private func completeReadBack(at index: Int, final: Bool) {
        let item = pending[index]
        guard let location = PasteLocation.readBack(item.receipt, in: item.field) else {
            if final {
                pending.remove(at: index)
                system.unobserve(item.field)
                Log.watch.debug(
                    "not watching take \(item.take, privacy: .public): the read-back failed")
            }
            return
        }
        pending.remove(at: index)
        // Earlier takes' watches in the element stay, and this one joins their message. Their
        // own reads take this paste as Awaaz's write: beside a region it moves it, inside one
        // it ends it.
        let message = ids(of: item.field).first.flatMap(watch)?.message ?? UUID()
        let units = Array(location.value.utf16)
        let lower = max(0, location.range.lowerBound - Self.margin)
        let upper = min(units.count, location.range.upperBound + Self.margin)
        let now = clock.now
        watches.append(
            Watch(
                id: nextID, take: item.take, message: message, field: item.field,
                bundleID: item.receipt.bundleID, appName: item.receipt.appName,
                pastedAt: item.receipt.insertedAt,
                pasted: location.text, began: item.began,
                region: WatchedRegion(range: location.range),
                window: FieldWindow(
                    start: lower, units: Array(units[lower..<upper]), fieldCount: units.count),
                notifying: item.notifying, lastActivity: now,
                keyDownsAtRead: clock.keyDownCount()))
        nextID += 1
        Log.watch.info(
            "watching take \(item.take, privacy: .public), \(location.range.count) units")
    }

    // MARK: Following edits

    /// Reads the field's length and, when anything may have moved, the window around the region;
    /// follows the edit, or ends the watch when the field emptied, went away or lost the region.
    private func refresh(_ id: Int, _ trigger: Trigger) {
        guard var watch = watch(id) else { return }
        let now = clock.now
        guard !watch.field.isSecure() else { return end(id, .secure) }
        let count: Int
        do {
            count = try watch.field.characterCount()
        } catch {
            return failedRead(id, error)
        }
        guard count > 0, !isBlank(watch.field, count: count) else {
            return endElement(of: id, .fieldEmptied)
        }
        guard count <= Self.lengthCap else { return end(id, .tooLong) }
        if count == watch.window.fieldCount, trigger == .poll, watch.heardValueChange {
            // The app reports its changes; an unmoved length on a poll needs no window read.
            return
        }
        let span = watch.window.span(forCount: count)
        guard let read = readUnits(watch.field, span) else {
            return failedRead(id, .failed)
        }
        let owning = now < watch.ownWriteUntil
        switch watch.window.change(toCount: count, read: read, at: span.lowerBound) {
        case .unchanged:
            break
        case .shifted(let delta):
            _ = watch.region.apply(
                FieldEdit(location: 0, removed: max(0, -delta), inserted: max(0, delta)))
        case .edit(let locations, let removed, let inserted):
            let location = resolve(locations, removed: removed, inserted: inserted, watch.field)
            let edit = FieldEdit(location: location, removed: removed, inserted: inserted)
            switch watch.region.apply(edit, own: owning) {
            case .outside:
                break
            case .inside:
                guard !owning else { return end(id, .ownWrite) }
                watch.lastEdit = now
                if trigger == .resume || !isUserInput(now: now) {
                    watch.isTouchedByOther = true
                }
            case .straddles:
                return end(id, owning ? .ownWrite : .straddled)
            case .replacedWhole:
                return end(id, owning ? .ownWrite : .undoneInApp)
            }
        case .unresolved:
            return end(id, owning ? .ownWrite : .lostTrack)
        }
        let lower = max(0, watch.region.range.lowerBound - Self.margin)
        let upper = min(count, watch.region.range.upperBound + Self.margin)
        let units: [UInt16]
        if lower >= span.lowerBound, upper <= span.upperBound {
            units = Array(read[(lower - span.lowerBound)..<(upper - span.lowerBound)])
        } else if let fresh = readUnits(watch.field, lower..<upper) {
            units = fresh
        } else {
            return failedRead(id, .failed)
        }
        let moved = count != watch.window.fieldCount || units != watch.window.units
        watch.window = FieldWindow(start: lower, units: units, fieldCount: count)
        watch.keyDownsAtRead = clock.keyDownCount()
        watch.failedReads = 0
        if moved, watch.isFocused {
            watch.lastActivity = now
        }
        store(watch)
    }

    /// The text in `range` as UTF-16 units, or nil when the read failed or came back the wrong
    /// length, as an app that counts differently would answer.
    /// Whether a field of `count` units is short enough to be an emptied composer and holds
    /// only whitespace or zero-width spaces.
    private func isBlank(_ field: any WatchableField, count: Int) -> Bool {
        guard count <= Self.blankLength, let text = try? field.string(in: 0..<count) else {
            return false
        }
        return text.unicodeScalars.allSatisfy {
            CharacterSet.whitespacesAndNewlines.contains($0) || $0 == "\u{200B}"
        }
    }

    private func readUnits(_ field: any WatchableField, _ range: Range<Int>) -> [UInt16]? {
        guard let text = try? field.string(in: range) else { return nil }
        let units = Array(text.utf16)
        return units.count == range.count ? units : nil
    }

    private func failedRead(_ id: Int, _ error: FieldReadError) {
        guard error == .failed else { return end(id, .invalid) }
        update(id) { $0.failedReads += 1 }
        if let watch = watch(id), watch.failedReads >= Self.failedReadLimit {
            end(id, .unreadable)
        }
    }

    /// Picks where an edit that could sit anywhere in `locations` really was, from the caret: it
    /// sits after inserted text and at a deletion. Without a caret, the latest place.
    private func resolve(
        _ locations: ClosedRange<Int>, removed: Int, inserted: Int, _ field: any WatchableField
    ) -> Int {
        guard locations.count > 1, let caret = field.selection()?.lowerBound else {
            return locations.upperBound
        }
        let location = caret - inserted
        return locations.contains(location) ? location : locations.upperBound
    }

    /// Whether the person pressed a key or the mouse in the last second, after Awaaz's own last
    /// synthesized stroke.
    private func isUserInput(now: Double) -> Bool {
        let since = clock.secondsSinceInput()
        guard since <= Self.inputWindow else { return false }
        return now - since > lastOwnInput + Self.ownInputSlack
    }

    // MARK: Focus

    private func suspend(_ id: Int) {
        update(id) {
            $0.isSuspended = true
            $0.isFocused = false
        }
    }

    private func resume(_ id: Int) {
        let now = clock.now
        update(id) {
            $0.isSuspended = false
            $0.isFocused = true
            $0.lastActivity = now
        }
        refresh(id, .resume)
    }

    // MARK: Ending

    /// Ends the watch and every other watch in its element with the same stop, each with its
    /// own result, as when the field emptied on send.
    private func endElement(of id: Int, _ stop: Stop) {
        guard let watch = watch(id) else { return }
        for id in ids(of: watch.field) {
            end(id, stop)
        }
    }

    /// Ends the watch, and reports it when `stop` comes with a result and the last-known text can
    /// be trusted: not mid-composition, and not older than the person's last keys before the
    /// field emptied or went away.
    private func end(_ id: Int, _ stop: Stop) {
        guard let index = watches.firstIndex(where: { $0.id == id }) else { return }
        let watch = watches.remove(at: index)
        system.unobserve(watch.field)
        var stop = stop
        if stop == .fieldEmptied || stop == .elementDestroyed, !watch.isSuspended,
            clock.keyDownCount() &- watch.keyDownsAtRead > 1
        {
            stop = .staleRead
        }
        if stop == .nextTake, !watch.isSuspended, watch.field.isComposing() {
            stop = .composing
        }
        Log.watch.info(
            "watch on take \(watch.take, privacy: .public) ended: \(stop.rawValue, privacy: .public)"
        )
        guard let ending = stop.ending else { return }
        let now = clock.now
        deliver(
            FieldWatchResult(
                take: watch.take, message: watch.message, bundleID: watch.bundleID,
                appName: watch.appName,
                pasted: watch.pasted, final: watch.text, isAllUser: !watch.isTouchedByOther,
                ending: ending, pastedAt: watch.pastedAt,
                lastEditAfter: watch.lastEdit.map { $0 - watch.began },
                endedAfter: now - watch.began,
                range: ending == .fieldEmptied || ending == .elementDestroyed
                    ? nil : watch.region.range))
    }

    // MARK: Registry

    private func watch(_ id: Int) -> Watch? {
        watches.first { $0.id == id }
    }

    private func ids(of field: any WatchableField) -> [Int] {
        watches.filter { $0.field.isSame(as: field) }.map(\.id)
    }

    /// The watches grouped by element, each group oldest first.
    private func elements() -> [[Int]] {
        var groups: [[Int]] = []
        for watch in watches where !groups.contains(where: { $0.contains(watch.id) }) {
            groups.append(ids(of: watch.field))
        }
        return groups
    }

    private func update(_ id: Int, _ change: (inout Watch) -> Void) {
        guard let index = watches.firstIndex(where: { $0.id == id }) else { return }
        change(&watches[index])
    }

    private func store(_ watch: Watch) {
        guard let index = watches.firstIndex(where: { $0.id == watch.id }) else { return }
        watches[index] = watch
    }

    static func isTerminal(_ bundleID: String?) -> Bool {
        AppProfileResolver(profiles: [.terminal]).profile(for: bundleID).id
            == AppProfile.terminal.id
    }
}
