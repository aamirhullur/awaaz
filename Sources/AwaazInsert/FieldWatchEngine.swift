import AwaazCore
import Foundation
import os

// ADR 0005 D71
final class FieldWatchEngine {
    // ADR 0005 D72
    static let lengthCap = 20000
    // ADR 0005 D73
    static let margin = 64
    // ADR 0005 D74
    static let blankLength = 2
    // ADR 0005 D75
    static let readBackWait = 0.5
    // ADR 0005 D76
    static let idleTimeout = 15.0
    // ADR 0005 D77
    static let longest = 300.0
    // ADR 0005 D78
    static let stableFor = 2.0
    // ADR 0005 D79
    static let inputWindow = 1.0
    // ADR 0005 D80
    static let ownWriteWindow = 1.0
    // ADR 0005 D81
    static let failedReadLimit = 8
    // ADR 0005 D82
    static let unwatchedClasses: Set<String> = [
        "xterm", "xterm-helper-textarea", "monaco-editor", "inputarea", "native-edit-context",
        "CodeMirror", "cm-editor", "cm-content",
    ]

    // ADR 0005 D83
    enum Stop: String {
        case fieldEmptied, elementDestroyed, nextTake, timedOut
        case secure, tooLong, invalid, unreadable, straddled, undoneInApp, ownWrite, lostTrack
        case appQuit, systemAsleep, composing, unstable, staleRead, stopped

        var ending: FieldWatchResult.Ending? {
            FieldWatchResult.Ending(rawValue: rawValue)
        }
    }

    private enum Trigger {
        case event, poll, resume
    }

    private enum Attention {
        case focused, unfocused, suspended
    }

    private struct Paste {
        let take: UUID
        let receipt: Receipt
        let field: any WatchableField
        let began: Double
    }

    private final class Watch {
        let paste: Paste
        // ADR 0005 D84
        let message: UUID
        let pasted: String
        var region: WatchedRegion
        var window: FieldWindow
        var heardValueChange = false
        var isTouchedByOther = false
        var attention = Attention.focused
        var lastActivity: Double
        var lastEdit: Double?
        var keyDownsAtRead: UInt32
        var failedReads = 0
        var ownWriteUntil = -Double.infinity

        init(_ paste: Paste, at location: PasteLocation, message: UUID, clock: any InputClock) {
            self.paste = paste
            self.message = message
            pasted = location.text
            region = WatchedRegion(range: location.range)
            let units = Array(location.value.utf16)
            let near = FieldWatchEngine.near(location.range, in: units.count)
            window = FieldWindow(
                start: near.lowerBound, units: Array(units[near]), fieldCount: units.count)
            lastActivity = clock.now
            keyDownsAtRead = clock.keyDownCount()
        }

        var field: any WatchableField {
            paste.field
        }

        var text: String {
            let lower = region.range.lowerBound - window.start
            let upper = region.range.upperBound - window.start
            guard lower >= 0, upper <= window.units.count else { return "" }
            return String(decoding: window.units[lower..<upper], as: UTF16.self)
        }
    }

    let system: any FieldWatchSystem
    private let clock: any InputClock
    private let deliver: (FieldWatchResult) -> Void
    private var pending: [Paste] = []
    private var watches: [Watch] = []
    private var lastOwnWrite = -Double.infinity

    // ADR 0005 D85
    init(
        system: any FieldWatchSystem, clock: any InputClock,
        deliver: @escaping (FieldWatchResult) -> Void
    ) {
        self.system = system
        self.clock = clock
        self.deliver = deliver
    }

    // ADR 0005 D86
    var isIdle: Bool {
        pending.isEmpty && watches.isEmpty
    }

    var watchCount: Int {
        watches.count
    }

    var pendingCount: Int {
        pending.count
    }

    // ADR 0005 D87
    func begin(_ receipt: Receipt, take: UUID, at time: Double) {
        ownWrite(pid: receipt.pid, at: time)
        let profile = AppProfileResolver(profiles: [.terminal]).profile(for: receipt.bundleID)
        guard !receipt.text.isEmpty, profile.id != AppProfile.terminal.id,
            let field = system.focusedField(),
            receipt.pid == nil || receipt.pid == field.pid, !field.isSecure(),
            Self.unwatchedClasses.isDisjoint(with: field.classNames())
        else {
            Log.watch.debug("not watching take \(take, privacy: .public)")
            return
        }
        system.observe(field)
        pending.append(Paste(take: take, receipt: receipt, field: field, began: time))
    }

    // ADR 0005 D88
    func takeWillStart() {
        let focused = system.focusedField()
        func isHere(_ field: any WatchableField) -> Bool {
            focused.map(field.isSame(as:)) ?? false
        }
        forget { !isHere($0.field) }
        for watch in watches {
            if watch.attention == .focused { refresh(watch, .event) }
            if !isHere(watch.field) { end([watch], .nextTake) }
        }
    }

    // ADR 0005 D89
    func ownWrite(pid: pid_t?, at time: Double) {
        lastOwnWrite = max(lastOwnWrite, time)
        for watch in watches where pid == nil || watch.field.pid == pid {
            watch.ownWriteUntil = time + Self.ownWriteWindow
        }
    }

    func endAll(_ stop: Stop) {
        forget { _ in true }
        end(watches, stop)
    }

    func appTerminated(_ pid: pid_t) {
        forget { $0.field.pid == pid }
        end(watches.filter { $0.field.pid == pid }, .appQuit)
    }

    func handle(_ event: FieldEvent) {
        switch event {
        case .valueChanged(let field):
            if let index = pending.firstIndex(where: { $0.field.isSame(as: field) }) {
                readBack(at: index, isLast: false)
            }
            for watch in watches(on: field) {
                watch.heardValueChange = true
                refresh(watch, .event)
            }
        case .selectionChanged(let field):
            for watch in watches(on: field) {
                refresh(watch, .event)
            }
        case .destroyed(let field):
            forget { $0.field.isSame(as: field) }
            end(watches(on: field), .elementDestroyed)
        case .focusChanged(let pid), .appActivated(let pid):
            for watch in watches where watch.field.pid == pid {
                follow(watch, isFocused: watch.field.isFocused())
            }
        case .appDeactivated(let pid):
            for watch in watches where watch.field.pid == pid {
                watch.attention = .suspended
            }
        }
    }

    // ADR 0005 D90
    func tick() {
        let now = clock.now
        while let index = pending.firstIndex(where: { now >= $0.began + Self.readBackWait }) {
            readBack(at: index, isLast: true)
        }
        let frontmost = watches.isEmpty ? nil : system.frontmostPID()
        var polled = watches
        while let field = polled.first?.field {
            for watch in watches(on: field) {
                poll(watch, frontmost: frontmost)
            }
            timeOut(watches(on: field), now: now)
            polled.removeAll { $0.field.isSame(as: field) }
        }
    }

    private func poll(_ watch: Watch, frontmost: pid_t?) {
        guard watches.contains(where: { $0 === watch }) else { return }
        guard frontmost == watch.field.pid else {
            watch.attention = .suspended
            return
        }
        let wasSuspended = watch.attention == .suspended
        follow(watch, isFocused: watch.field.isFocused())
        if !wasSuspended { refresh(watch, .poll) }
    }

    // ADR 0005 D91
    private func timeOut(_ group: [Watch], now: Double) {
        guard let oldest = group.map(\.paste.began).min(),
            let active = group.map(\.lastActivity).max()
        else { return }
        func isQuiet(_ watch: Watch) -> Bool {
            now - (watch.lastEdit ?? watch.paste.began) >= Self.stableFor
        }
        if now - oldest >= Self.longest {
            for watch in group {
                if watch.attention == .suspended {
                    end([watch], .timedOut)
                } else if !isQuiet(watch) {
                    end([watch], .unstable)
                } else {
                    end([watch], watch.field.isComposing() ? .composing : .timedOut)
                }
            }
        } else if now - active >= Self.idleTimeout,
            group.allSatisfy({ $0.attention != .suspended && isQuiet($0) }),
            !group[0].field.isComposing()
        {
            end(group, .timedOut)
        }
    }

    private func readBack(at index: Int, isLast: Bool) {
        let paste = pending[index]
        let location = PasteLocation.readBack(paste.receipt, in: paste.field)
        guard location != nil || isLast else { return }
        pending.remove(at: index)
        guard let location else {
            system.unobserve(paste.field)
            Log.watch.debug(
                "not watching take \(paste.take, privacy: .public): the read-back failed")
            return
        }
        // ADR 0005 D92
        let message = watches(on: paste.field).first?.message ?? UUID()
        watches.append(Watch(paste, at: location, message: message, clock: clock))
        Log.watch.info(
            "watching take \(paste.take, privacy: .public), \(location.range.count) units")
    }

    private func follow(_ watch: Watch, isFocused: Bool) {
        switch (watch.attention, isFocused) {
        case (.suspended, true):
            watch.attention = .focused
            watch.lastActivity = clock.now
            refresh(watch, .resume)
        case (.suspended, false): break
        case (_, true): watch.attention = .focused
        case (_, false): watch.attention = .unfocused
        }
    }

    private func refresh(_ watch: Watch, _ trigger: Trigger) {
        guard watches.contains(where: { $0 === watch }) else { return }
        do {
            guard let stop = try reread(watch, trigger) else { return }
            // ADR 0005 D97
            end(stop == .fieldEmptied ? watches(on: watch.field) : [watch], stop)
        } catch {
            switch error {
            case .moved: break
            case .invalid: end([watch], .invalid)
            case .failed:
                watch.failedReads += 1
                if watch.failedReads >= Self.failedReadLimit { end([watch], .unreadable) }
            }
        }
    }

    // ADR 0005 D93
    private func reread(_ watch: Watch, _ trigger: Trigger) throws(FieldReadError) -> Stop? {
        let now = clock.now
        guard !watch.field.isSecure() else { return .secure }
        let count = try watch.field.characterCount()
        guard count > 0 else { return .fieldEmptied }
        if count <= Self.blankLength {
            do {
                if try Self.isBlank(read(watch.field, 0..<count, count: count)) {
                    return .fieldEmptied
                }
            } catch {
                if error == .moved { throw error }
            }
        }
        guard count <= Self.lengthCap else { return .tooLong }
        // ADR 0005 D94
        if count == watch.window.fieldCount, trigger == .poll, watch.heardValueChange {
            return nil
        }
        let span = watch.window.span(forCount: count)
        let fresh = try read(watch.field, span, count: count)
        let isOwn = now < watch.ownWriteUntil
        var region = watch.region
        var lastEdit = watch.lastEdit
        var isTouchedByOther = watch.isTouchedByOther
        switch watch.window.change(toCount: count, read: fresh, at: span.lowerBound) {
        case .unchanged: break
        case .shifted(let delta):
            _ = region.apply(
                FieldEdit(location: 0, removed: max(0, -delta), inserted: max(0, delta)))
        case .edit(let locations, let removed, let inserted):
            let edit = FieldEdit(
                location: resolve(locations, inserted: inserted, watch.field), removed: removed,
                inserted: inserted)
            switch region.apply(edit, own: isOwn) {
            case .outside: break
            case .inside:
                if isOwn { return .ownWrite }
                lastEdit = now
                if trigger == .resume || !isUserInput(now: now) { isTouchedByOther = true }
            case .straddles: return isOwn ? .ownWrite : .straddled
            case .replacedWhole: return isOwn ? .ownWrite : .undoneInApp
            }
        case .unresolved: return isOwn ? .ownWrite : .lostTrack
        }
        let near = Self.near(region.range, in: count)
        let units: [UInt16]
        if near.lowerBound >= span.lowerBound, near.upperBound <= span.upperBound {
            units = Array(fresh.dropFirst(near.lowerBound - span.lowerBound).prefix(near.count))
        } else {
            units = try read(watch.field, near, count: count)
        }
        if watch.attention == .focused,
            count != watch.window.fieldCount || units != watch.window.units
        {
            watch.lastActivity = now
        }
        watch.lastEdit = lastEdit
        watch.isTouchedByOther = isTouchedByOther
        watch.region = region
        watch.window = FieldWindow(start: near.lowerBound, units: units, fieldCount: count)
        watch.keyDownsAtRead = clock.keyDownCount()
        watch.failedReads = 0
        return nil
    }

    private static func near(_ range: Range<Int>, in count: Int) -> Range<Int> {
        max(0, range.lowerBound - margin)..<min(count, range.upperBound + margin)
    }

    private static func isBlank(_ units: [UInt16]) -> Bool {
        String(decoding: units, as: UTF16.self).unicodeScalars.allSatisfy {
            CharacterSet.whitespacesAndNewlines.contains($0) || $0 == "\u{200B}"
        }
    }

    // ADR 0005 D256
    private func read(
        _ field: any WatchableField, _ range: Range<Int>, count: Int
    ) throws(FieldReadError) -> [UInt16] {
        let text = try? field.string(in: range)
        guard try field.characterCount() == count else { throw .moved }
        guard let text, text.utf16.count == range.count else { throw .failed }
        return Array(text.utf16)
    }

    // ADR 0005 D95
    private func resolve(
        _ locations: ClosedRange<Int>, inserted: Int, _ field: any WatchableField
    ) -> Int {
        guard locations.count > 1, let caret = field.selection()?.lowerBound,
            locations.contains(caret - inserted)
        else { return locations.upperBound }
        return caret - inserted
    }

    // ADR 0005 D96
    private func isUserInput(now: Double) -> Bool {
        let last = clock.lastInput()
        return now - last <= Self.inputWindow && last > lastOwnWrite
    }

    private func forget(where isGone: (Paste) -> Bool) {
        for paste in pending where isGone(paste) {
            system.unobserve(paste.field)
        }
        pending.removeAll(where: isGone)
    }

    // ADR 0005 D98
    private func end(_ ended: [Watch], _ stop: Stop) {
        for watch in ended {
            guard let index = watches.firstIndex(where: { $0 === watch }) else { continue }
            watches.remove(at: index)
            system.unobserve(watch.field)
            let isGone = stop == .fieldEmptied || stop == .elementDestroyed
            var stop = stop
            if watch.attention != .suspended {
                if isGone, clock.keyDownCount() &- watch.keyDownsAtRead > 1 {
                    stop = .staleRead
                } else if stop == .nextTake, watch.field.isComposing() {
                    stop = .composing
                }
            }
            let paste = watch.paste
            Log.watch.info(
                "watch on take \(paste.take, privacy: .public) ended: \(stop.rawValue, privacy: .public)"
            )
            guard let ending = stop.ending else { continue }
            deliver(
                FieldWatchResult(
                    take: paste.take, message: watch.message, bundleID: paste.receipt.bundleID,
                    appName: paste.receipt.appName, pasted: watch.pasted, final: watch.text,
                    isAllUser: !watch.isTouchedByOther, ending: ending,
                    pastedAt: paste.receipt.insertedAt,
                    lastEditAfter: watch.lastEdit.map { $0 - paste.began },
                    endedAfter: clock.now - paste.began, range: isGone ? nil : watch.region.range,
                    pid: watch.field.pid))
        }
    }

    private func watches(on field: any WatchableField) -> [Watch] {
        watches.filter { $0.field.isSame(as: field) }
    }
}
