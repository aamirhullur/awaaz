import AVFAudio
import Synchronization

// ADR 0013 D100
public nonisolated final class HostTime: Sendable {
    private let ticks: Mutex<UInt64>

    public init(seconds: Double) {
        ticks = Mutex(AVAudioTime.hostTime(forSeconds: seconds))
    }

    public var now: UInt64 { ticks.withLock { $0 } }

    public func pass(_ seconds: Double) {
        ticks.withLock { $0 += AVAudioTime.hostTime(forSeconds: seconds) }
    }
}
