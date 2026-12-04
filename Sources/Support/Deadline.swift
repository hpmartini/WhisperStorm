import Foundation

/// Runs `operation`, but stops waiting for it after `seconds`: nil then.
/// Unlike a task group, this returns even when the operation ignores
/// cancellation (an actor busy loading a model does); the operation keeps
/// running; `onLate` receives its value if it finishes after the deadline (never when the deadline did not fire).
func withDeadline<T: Sendable>(
    seconds: TimeInterval,
    onLate: (@Sendable (T) -> Void)? = nil,
    _ operation: @escaping @Sendable () async -> T
) async -> T? {
    let once = ResumeOnce<T?>()
    return await withCheckedContinuation { continuation in
        once.set(continuation)
        let work = Task {
            let value = await operation()
            if !once.resume(value) { onLate?(value) }
        }
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            work.cancel()
            once.resume(nil)
        }
    }
}

/// How long the final Whisper pass may take once the model is loaded before
/// the dictation ends with an error: 60 s plus half the recording. A pass
/// normally takes a few percent of the audio's length, so this only ends a
/// stalled pass, never a slow one on a busy machine.
func finalPassDeadline(recordingDuration: TimeInterval) -> TimeInterval {
    60 + recordingDuration / 2
}

/// Resumes a continuation with the first value only.
private final class ResumeOnce<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Never>?
    private var pending: T?
    private var done = false

    func set(_ continuation: CheckedContinuation<T, Never>) {
        let value: T? = lock.withLock {
            if done, let pending { self.pending = nil; return pending }
            self.continuation = continuation
            return nil
        }
        if let value { continuation.resume(returning: value) }
    }

    /// True when this call was the first and decided the result.
    @discardableResult
    func resume(_ value: T) -> Bool {
        var first = true
        let continuation: CheckedContinuation<T, Never>? = lock.withLock {
            guard !done else { first = false; return nil }
            done = true
            if let continuation = self.continuation {
                self.continuation = nil
                return continuation
            }
            pending = value
            return nil
        }
        continuation?.resume(returning: value)
        return first
    }
}
