import Foundation

// ADR 0012 D30
struct CrashRecord {
    static let key = "crashes"
    static let limit = 20

    let defaults: UserDefaults

    func append(at date: Date, reason: String) {
        let entries = defaults.array(forKey: Self.key) as? [[String: Any]] ?? []
        let entry: [String: Any] = ["at": date.timeIntervalSince1970, "reason": reason]
        defaults.set(Array((entries + [entry]).suffix(Self.limit)), forKey: Self.key)
    }

    func load() -> [(at: Date, reason: String)] {
        (defaults.array(forKey: Self.key) as? [[String: Any]] ?? []).compactMap { entry in
            guard let at = entry["at"] as? Double, let reason = entry["reason"] as? String
            else { return nil }
            return (Date(timeIntervalSince1970: at), reason)
        }
    }
}
