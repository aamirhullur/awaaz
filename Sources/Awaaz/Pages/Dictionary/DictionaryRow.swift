import AwaazStore
import Foundation

struct DictionaryRow: Identifiable, Hashable {
    struct History: Hashable {
        let origin: ReplacementOrigin
        // ADR 0007 D18
        let createdAt: Date?
        let appName: String?
        let firedCount: Int?
    }

    let heard: String
    let written: String
    // ADR 0007 D19
    var history: History?

    var isWord: Bool {
        heard == written
    }

    var isLearned: Bool {
        history?.origin == .learned
    }

    var id: String {
        (isWord ? "word:" : "replacement:") + heard
    }

    var trimmed: DictionaryRow {
        DictionaryRow(
            heard: heard.trimmingCharacters(in: .whitespacesAndNewlines),
            written: written.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    func hasSameSides(as other: DictionaryRow?) -> Bool {
        heard == other?.heard && written == other?.written
    }

    func matches(_ query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        return heard.localizedStandardContains(query) || written.localizedStandardContains(query)
    }
}
