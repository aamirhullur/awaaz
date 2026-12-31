import os

package enum Race {
    // ADR 0002 D105
    /// What `task` gives, or nil once `ends` returns true before it; neither is waited for after the other.
    package static func value<Value: Sendable>(
        of task: Task<Value?, Never>, orUntil ends: @escaping @Sendable () async -> Bool
    ) async -> Value? {
        await withCheckedContinuation { continuation in
            let pending = OSAllocatedUnfairLock<CheckedContinuation<Value?, Never>?>(
                initialState: continuation)
            let resume: @Sendable (Value?) -> Void = { value in
                pending.withLock { waiting in
                    waiting?.resume(returning: value)
                    waiting = nil
                }
            }
            Task { resume(await task.value) }
            Task {
                if await ends() { resume(nil) }
            }
        }
    }
}
