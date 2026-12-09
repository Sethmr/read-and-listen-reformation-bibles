import os

/// A value that is read and changed only while a lock is held. It is used the way
/// `Synchronization.Mutex` is, which needs iOS 18; this rests on the unfair lock that iOS 16
/// already has, so the package runs on iOS 17.
struct Locked<State: Sendable>: Sendable {
    private let lock: OSAllocatedUnfairLock<State>

    init(_ initial: State) {
        lock = OSAllocatedUnfairLock(initialState: initial)
    }

    /// Runs `body` with the lock held. Keep it short and never call back into the same value.
    func withLock<Result: Sendable>(_ body: (inout State) throws -> Result) rethrows -> Result {
        try lock.withLockUnchecked(body)
    }
}
