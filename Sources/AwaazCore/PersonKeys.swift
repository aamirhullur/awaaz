import Synchronization

// ADR 0004 D87
/// The person's own key downs as the hotkey tap sees them: Awaaz's tagged keys left out, autorepeats kept.
public final class PersonKeys: Sendable {
    /// The event source user data on every key event Awaaz posts.
    public static let awaazTag: Int64 = 0x41_7761_617A

    private struct State {
        var lastDown = -Double.infinity
        var downs: UInt32 = 0
        var isWatched = false
        var watchChanged: (@Sendable () -> Void)?
    }

    private let state = Mutex(State())

    /// No key downs yet, and no paste watched.
    public init() {}

    /// When the person's latest key went down, in seconds on the uptime clock.
    public var lastDown: Double {
        state.withLock { $0.lastDown }
    }

    /// How many key downs the person has made, a counter that only moves forward.
    public var downs: UInt32 {
        state.withLock { $0.downs }
    }

    /// Whether a paste is being watched, which is when the tap must see key downs.
    public var isWatched: Bool {
        state.withLock { $0.isWatched }
    }

    /// A key went down or repeated at `time` on the uptime clock, nil when unknown; it counts, and this is true, unless `userData` is Awaaz's tag.
    @discardableResult public func keyDown(userData: Int64, at time: Double?) -> Bool {
        guard userData != Self.awaazTag else { return false }
        state.withLock { state in
            if let time {
                state.lastDown = max(state.lastDown, time)
            }
            state.downs &+= 1
        }
        return true
    }

    /// Starts or stops watching a paste, and calls the tap's handler when that changes.
    public func watch(_ watched: Bool) {
        let changed: (@Sendable () -> Void)? = state.withLock { state in
            guard state.isWatched != watched else { return nil }
            state.isWatched = watched
            return state.watchChanged
        }
        changed?()
    }

    /// Calls `changed`, in place of any earlier handler, each time `isWatched` changes.
    public func onWatchChange(_ changed: @escaping @Sendable () -> Void) {
        state.withLock { $0.watchChanged = changed }
    }
}
