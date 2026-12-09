import Foundation
import Testing

@Suite(.enabled(if: ProcessInfo.processInfo.environment["AWAAZ_CRASH_ON_PURPOSE"] == "1"))
struct CrashOnPurposeTests {
    @Test func aWriteThroughABadPointerCrashes() {
        Self.writeThroughABadPointer()
    }

    @inline(never)
    static func writeThroughABadPointer() {
        let bad = UnsafeMutablePointer<Int>(bitPattern: 0x10)!
        bad.pointee = 1
    }
}
