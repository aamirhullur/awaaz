import AwaazCore
import AwaazStore
import AwaazWriting
import Foundation

// ADR 0009 D45
struct TakeLine: Equatable, Identifiable {
    enum Action: Equatable {
        case undoLearned(spoken: String)
        case setReplacement(Replacement)
        case removeLearned(spoken: String)
        case removeTyped(spoken: String)
        case removeWord(String)
        case undoAddedWord(String, heard: String)
    }

    let id: Int
    let text: String
    let actionTitle: String?
    let action: Action?
    let underlines: [NSRange]

    // ADR 0009 D46
    static func lines(
        text: String, changes: [DictionaryChange], outcomes: [FixOutcome],
        records: [ReplacementRecord], words: [String]
    ) -> [TakeLine] {
        var lines: [TakeLine] = []
        func add(_ text: String, _ action: (String, Action)?, underlines: [NSRange]) {
            lines.append(
                TakeLine(
                    id: lines.count, text: text, actionTitle: action?.0, action: action?.1,
                    underlines: underlines))
        }
        for outcome in outcomes {
            guard let line = Self.line(for: outcome, records: records, words: words) else {
                continue
            }
            add(
                line.text, line.action,
                underlines: place(outcome.pasted, at: outcome.range, in: text).map { [$0] } ?? [])
        }
        let removed = Set(
            outcomes.filter { $0.kind == .ruleRemoved }.compactMap {
                $0.spoken.map(Replacement.key)
            })
        // ADR 0009 D47
        var groups: [[DictionaryChange]] = []
        for change in changes {
            if case .replacement(let rule) = change.origin,
                removed.contains(Replacement.key(rule.spoken))
            {
                continue
            }
            if let index = groups.firstIndex(where: {
                $0[0].origin == change.origin && $0[0].heard == change.heard
                    && $0[0].written == change.written
            }) {
                groups[index].append(change)
            } else {
                groups.append([change])
            }
        }
        for group in groups {
            let line = Self.line(for: group[0], records: records, words: words)
            add(
                line.text, line.action,
                underlines: group.compactMap { place($0.written, at: $0.range, in: text) })
        }
        return lines
    }

    private static func line(
        for outcome: FixOutcome, records: [ReplacementRecord], words: [String]
    ) -> (text: String, action: (String, Action)?)? {
        let spoken = outcome.spoken ?? ""
        let written = outcome.written ?? ""
        let rules = records.filter {
            Replacement.key($0.replacement.spoken) == Replacement.key(spoken)
        }
        switch outcome.kind {
        case .learned:
            guard !outcome.noticed,
                let rule = rules.first(where: {
                    $0.origin == .learned && $0.replacement.written == written
                })
            else { return nil }
            return (
                "You changed this to \(outcome.typed) after it was pasted. It is in your Dictionary now.",
                ("Undo", .undoLearned(spoken: rule.replacement.spoken))
            )
        case .addedWord:
            guard words.contains(written),
                !rules.contains(where: { $0.replacement.written == written })
            else { return nil }
            let always = (
                "Always write \(written)",
                Action.setReplacement(Replacement(spoken: spoken, written: written))
            )
            // ADR 0009 D48
            if outcome.noticed { return ("\(written) is in your Dictionary as a word.", always) }
            let heard =
                spoken.contains(" ")
                ? "\(spoken) are everyday words" : "\(spoken) is an everyday word"
            return (
                "You changed this to \(outcome.typed). \(heard), so awaaz will not change it everywhere. \(written) is in your Dictionary as a word.",
                always
            )
        case .addedDigitWord:
            guard words.contains(written) else { return nil }
            let undo = ("Undo", Action.undoAddedWord(written, heard: spoken))
            if outcome.noticed { return ("\(written) is in your Dictionary as a word.", undo) }
            return (
                "You changed this to \(outcome.typed) after it was pasted. \(written) is in your Dictionary as a word.",
                undo
            )
        case .everydayWords:
            return (
                "You changed this to \(outcome.typed). Both are everyday words, so nothing was learned.",
                nil
            )
        case .ruleRemoved:
            guard rules.isEmpty else { return nil }
            return (
                "You changed \(written) back in \(times(outcome.reverts)) takes, so \(spoken) to \(written) is out of your Dictionary.",
                ("Add it back", .setReplacement(Replacement(spoken: spoken, written: written)))
            )
        }
    }

    private static func line(
        for change: DictionaryChange, records: [ReplacementRecord], words: [String]
    ) -> (text: String, action: (String, Action)?) {
        let lead = "Changed by your dictionary: \(change.heard) to \(change.written)"
        let misfire: FixMisfire
        switch change.origin {
        case .replacement(let rule): misfire = .replacement(rule)
        case .matcher(let term): misfire = .matcher(term: term)
        case .heard, .snippet, .command, .cleanup: return (lead, nil)
        }
        var record = FixLearning.record(of: misfire, among: records)
        // ADR 0009 D49
        if case .replacement(let rule) = change.origin, record?.replacement.written != rule.written
        {
            record = nil
        }
        if let record {
            let spoken = record.replacement.spoken
            return (
                "\(lead), \(FixLearning.origin(of: record))",
                (
                    "Remove",
                    record.origin == .learned
                        ? .removeLearned(spoken: spoken) : .removeTyped(spoken: spoken)
                )
            )
        }
        if case .matcher(let term) = change.origin, words.contains(term) {
            return ("\(lead), a word in your Dictionary", ("Remove", .removeWord(term)))
        }
        return ("\(lead), no longer in your Dictionary", nil)
    }

    static func place(_ words: String, at range: Range<Int>?, in text: String) -> NSRange? {
        guard !words.isEmpty else { return nil }
        let string = text as NSString
        if let range, range.upperBound <= string.length {
            let at = NSRange(location: range.lowerBound, length: range.count)
            if string.substring(with: at) == words { return at }
        }
        let found = string.range(of: words)
        guard found.location != NSNotFound else { return nil }
        let after = NSMaxRange(found)
        let again = string.range(
            of: words, range: NSRange(location: after, length: string.length - after))
        return again.location == NSNotFound ? found : nil
    }

    private static func times(_ count: Int) -> String {
        spelled.string(from: NSNumber(value: count)) ?? "\(count)"
    }

    private static let spelled: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .spellOut
        return formatter
    }()
}
