import Foundation

/// The times of the recent relaunches, kept in the app's own defaults: each launch starts a new
/// helper, so the crash loop guard needs a memory that outlives every one of them. Wall clock
/// time, since it is read across processes.
struct RelaunchHistory {
    static let key = "crashRelaunches"

    let defaults: UserDefaults

    func load() -> [Date] {
        (defaults.array(forKey: Self.key) as? [Double] ?? []).map(Date.init(timeIntervalSince1970:))
    }

    func save(_ relaunches: [Date]) {
        defaults.set(relaunches.map(\.timeIntervalSince1970), forKey: Self.key)
    }
}
