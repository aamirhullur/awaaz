import Foundation

// Experiment: does a path-named UserDefaults suite read back an older value under load?
final class Flushing: UserDefaults, @unchecked Sendable {
    override func set(_ value: Any?, forKey defaultName: String) {
        super.set(value, forKey: defaultName)
        synchronize()
    }
}
func path() -> String { NSTemporaryDirectory() + "prefs-exp-\(UUID().uuidString)" }
func remove(_ name: String) {
    let d = UserDefaults(suiteName: name)
    d?.removePersistentDomain(forName: name)
    d?.synchronize()
    try? FileManager.default.removeItem(atPath: name + ".plist")
}
let mode = CommandLine.arguments[1]
let threads = Int(CommandLine.arguments[2])!
let seconds = Double(CommandLine.arguments[3])!
let lock = NSLock()
var stale = 0, total = 0, firstOnly = 0
var samples: [String] = []
let end = Date().addingTimeInterval(seconds)
DispatchQueue.concurrentPerform(iterations: threads) { _ in
    while Date() < end {
        let n = path()
        let d: UserDefaults = mode == "subclass" ? Flushing(suiteName: n)! : UserDefaults(suiteName: n)!
        var s: [Double] = []
        var seen: [[Double]] = []
        for v in [0.0, 10, 20, 120] {
            seen.append(d.array(forKey: "k") as? [Double] ?? [])
            s = Array(s.suffix(2)) + [v]
            d.set(s, forKey: "k")
            if mode == "sync" { d.synchronize() }
            let e = d.array(forKey: "c") as? [Double] ?? []
            d.set(e + [v], forKey: "c")
        }
        let got = d.array(forKey: "k") as? [Double] ?? []
        lock.lock()
        total += 1
        if got != s {
            stale += 1
            if got == [0] { firstOnly += 1 }
            if samples.count < 10 { samples.append("reads \(seen) final \(got) want \(s)") }
        }
        lock.unlock()
        remove(n)
    }
}
print("\(mode): stale \(stale) of \(total), first-only \(firstOnly)")
samples.forEach { print("  \($0)") }
