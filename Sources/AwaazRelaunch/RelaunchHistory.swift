import Foundation

// ADR 0012 D34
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
