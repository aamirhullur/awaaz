import Foundation

/// Every crash the helper saw, newest last, kept in the app's own defaults for the app to read
/// at its next launch and tell the person (`CrashNotice`, in the Awaaz target, reads the same
/// key and shape): a crash relaunches the app in under a second, so without it no one would
/// know (2026-10-28: Awaaz crashed twice and nothing said so). Each entry is the wall clock
/// time and how the app ended, as plain property list values the app can read without this
/// module.
struct CrashRecord {
    static let key = "crashes"
    /// How many are kept; older ones drop out.
    static let limit = 20

    let defaults: UserDefaults

    func append(at date: Date, reason: String) {
        let entries = defaults.array(forKey: Self.key) as? [[String: Any]] ?? []
        let entry: [String: Any] = ["at": date.timeIntervalSince1970, "reason": reason]
        defaults.set(Array((entries + [entry]).suffix(Self.limit)), forKey: Self.key)
    }

    /// The crashes recorded, oldest first: when, and how the app ended.
    func load() -> [(at: Date, reason: String)] {
        (defaults.array(forKey: Self.key) as? [[String: Any]] ?? []).compactMap { entry in
            guard let at = entry["at"] as? Double, let reason = entry["reason"] as? String
            else { return nil }
            return (Date(timeIntervalSince1970: at), reason)
        }
    }
}
