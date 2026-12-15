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

    private enum Trigger {
        case notification
        case poll
        case resume
        case final
    }

    // ADR 0005 D256
    private enum Read {
        case units([UInt16])
        case failed(FieldReadError)
        case moved
    }

    private struct Pending {
        var take: UUID
        var receipt: Receipt
        var field: any WatchableField
        var began: Double
        var deadline: Double
        var notifying: Bool
    }

    private struct Watch {
        var id: Int
        var take: UUID
        // ADR 0005 D84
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

    // ADR 0005 D88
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

    // ADR 0005 D89
    func ownWrite(pid: pid_t?, at time: Double) {
        lastOwnWrite = max(lastOwnWrite, time)
        for index in watches.indices where pid == nil || watches[index].pid == pid {
            watches[index].ownWriteUntil = time + Self.ownWriteWindow
        }
    }

    func endAll(_ stop: Stop) {
        for item in pending {
            system.unobserve(item.field)
        }
        pending.removeAll()
        for id in watches.map(\.id) {
            end(id, stop)
        }
    }

    func appTerminated(_ pid: pid_t) {
        for item in pending where item.field.pid == pid {
            system.unobserve(item.field)
        }
        pending.removeAll { $0.field.pid == pid }
        for watch in watches where watch.pid == pid {
            end(watch.id, .appQuit)
        }
    }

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

    // ADR 0005 D90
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

    // ADR 0005 D91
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
        // ADR 0005 D92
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

    // ADR 0005 D93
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
        guard count > 0 else { return endElement(of: id, .fieldEmptied) }
        if count <= Self.blankLength {
            switch read(watch.field, 0..<count, count: count) {
            case .moved:
                return
            case .units(let units) where Self.isBlank(units):
                return endElement(of: id, .fieldEmptied)
            case .units, .failed:
                break
            }
        }
        guard count <= Self.lengthCap else { return end(id, .tooLong) }
        if count == watch.window.fieldCount, trigger == .poll, watch.heardValueChange {
            // ADR 0005 D94
            return
        }
        let span = watch.window.span(forCount: count)
        let read: [UInt16]
        switch self.read(watch.field, span, count: count) {
        case .units(let units):
            read = units
        case .failed(let error):
            return failedRead(id, error)
        case .moved:
            return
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
        } else {
            switch self.read(watch.field, lower..<upper, count: count) {
            case .units(let fresh):
                units = fresh
            case .failed(let error):
                return failedRead(id, error)
            case .moved:
                return
            }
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

    private static func isBlank(_ units: [UInt16]) -> Bool {
        String(decoding: units, as: UTF16.self).unicodeScalars.allSatisfy {
            CharacterSet.whitespacesAndNewlines.contains($0) || $0 == "\u{200B}"
        }
    }

    // ADR 0005 D256
    private func read(_ field: any WatchableField, _ range: Range<Int>, count: Int) -> Read {
        let text = try? field.string(in: range)
        do {
            guard try field.characterCount() == count else { return .moved }
        } catch {
            return .failed(error)
        }
        guard let units = text.map({ Array($0.utf16) }), units.count == range.count else {
            return .failed(.failed)
        }
        return .units(units)
    }

    private func failedRead(_ id: Int, _ error: FieldReadError) {
        guard error == .failed else { return end(id, .invalid) }
        update(id) { $0.failedReads += 1 }
        if let watch = watch(id), watch.failedReads >= Self.failedReadLimit {
            end(id, .unreadable)
        }
    }

    // ADR 0005 D95
    private func resolve(
        _ locations: ClosedRange<Int>, removed: Int, inserted: Int, _ field: any WatchableField
    ) -> Int {
        guard locations.count > 1, let caret = field.selection()?.lowerBound else {
            return locations.upperBound
        }
        let location = caret - inserted
        return locations.contains(location) ? location : locations.upperBound
    }

    // ADR 0005 D96
    private func isUserInput(now: Double) -> Bool {
        let last = clock.lastInput()
        return now - last <= Self.inputWindow && last > lastOwnWrite
    }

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

    // ADR 0005 D97
    private func endElement(of id: Int, _ stop: Stop) {
        guard let watch = watch(id) else { return }
        for id in ids(of: watch.field) {
            end(id, stop)
        }
    }

    // ADR 0005 D98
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
                    ? nil : watch.region.range, pid: watch.pid))
    }

    private func watch(_ id: Int) -> Watch? {
        watches.first { $0.id == id }
    }

    private func ids(of field: any WatchableField) -> [Int] {
        watches.filter { $0.field.isSame(as: field) }.map(\.id)
    }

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
