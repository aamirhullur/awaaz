import AwaazCore
import Darwin
import Foundation

let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments.first {
case "shape": try shape(arguments[1])
case "shape-time": try shapeTime(arguments[1], repeats: Int(arguments[2])!)
case "linkage": try linkage(windows: Int(arguments[1])!, runs: Int(arguments[2])!)
case "mel": try mel(runs: Int(arguments[1])!)
case "store": try await store(count: Int(arguments[1])!, in: arguments[2])
case "transcribe":
    try await transcribe(models: arguments[1], wav: arguments[2], runs: Int(arguments[3])!)
default:
    print("usage: bench shape FILE | shape-time FILE N | linkage WINDOWS RUNS | mel RUNS")
    print("       bench store COUNT FOLDER | transcribe MODELS WAV RUNS")
    exit(2)
}

func milliseconds(_ work: () throws -> Void) rethrows -> Double {
    let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
    try work()
    return Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - start) / 1e6
}

func milliseconds(_ work: () async throws -> Void) async rethrows -> Double {
    let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
    try await work()
    return Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - start) / 1e6
}

func report(_ name: String, _ times: [Double], check: String = "") {
    let sorted = times.sorted()
    print("\(name) | least \(sorted[0]) ms | middle \(sorted[sorted.count / 2]) ms | check \(check)")
}

struct Dice {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func signed() -> Double { Double(next() >> 11) * 2.220446049250313e-16 - 1 }
}
