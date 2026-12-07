//
//  Task+Timeout.swift
//  Easydict
//
//  Created by tisfeng on 2026/4/12.
//

import Foundation

// MARK: - TaskTimeoutError

/// An error that indicates a task exceeded the provided timeout duration.
struct TaskTimeoutError: Error, Equatable {}

// MARK: - Task Timeout Extension

extension Task where Success == Never, Failure == Never {
    /// Runs an asynchronous operation and fails if it does not complete before the timeout expires.
    ///
    /// The deadline runs on a dispatch queue so it can fire while the operation blocks a Swift
    /// executor. A timeout or caller cancellation resumes immediately and cancels the operation.
    ///
    /// - Parameters:
    ///   - seconds: The timeout duration in seconds.
    ///   - operation: The asynchronous operation to execute.
    /// - Returns: The value returned by `operation` when it finishes before the timeout expires.
    /// - Throws: `TaskTimeoutError` on timeout, `CancellationError` on caller cancellation,
    ///   or any error thrown by `operation`.
    ///
    /// - Example:
    /// ```swift
    /// let value = try await Task.withTimeout(seconds: 2) {
    ///     try await fetchRemoteConfig()
    /// }
    /// ```
    ///
    /// - SeeAlso: https://github.com/swiftlang/swift-subprocess/issues/65#issuecomment-2970966110
    static func withTimeout<T: Sendable>(
        seconds: TimeInterval,
        operation: @escaping @Sendable () async throws -> T
    ) async throws
        -> T {
        guard seconds > 0, seconds.isFinite else {
            throw TaskTimeoutError()
        }
        try Task.checkCancellation()
        let deadline = DispatchTime.now() + seconds
        let race = TimeoutRace<T>()
        let priority = Task.currentPriority

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard race.begin(with: continuation) else { return }
                DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: deadline) {
                    race.finish(.failure(TaskTimeoutError()), cancelOperation: true)
                }
                let task = _Concurrency.Task.detached(priority: priority) {
                    let result: Result<T, Error>
                    do {
                        try Task.checkCancellation()
                        result = .success(try await operation())
                    } catch {
                        result = .failure(error)
                    }
                    // A result that arrives after the deadline cannot win against a delayed timer.
                    race.finish(DispatchTime.now() < deadline ? result : .failure(TaskTimeoutError()))
                }
                race.setOperation(task)
            }
        } onCancel: {
            race.finish(.failure(CancellationError()), cancelOperation: true)
        }
    }
}

// MARK: - TimeoutRace

/// The lock protects the winner, continuation and operation even when cancellation arrives during setup.
private final class TimeoutRace<T: Sendable>: @unchecked Sendable {
    // MARK: Internal

    func begin(with continuation: CheckedContinuation<T, Error>) -> Bool {
        let started = lock.withLock {
            guard !finished else { return false }
            self.continuation = continuation
            return true
        }
        if !started {
            continuation.resume(throwing: CancellationError())
        }
        return started
    }

    func setOperation(_ operation: Task<(), Never>) {
        let stillRunning = lock.withLock {
            guard !finished else { return false }
            self.operation = operation
            return true
        }
        if !stillRunning { operation.cancel() }
    }

    func finish(_ result: Result<T, Error>, cancelOperation: Bool = false) {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }
        finished = true
        let continuation = continuation
        let operation = operation
        self.continuation = nil
        self.operation = nil
        lock.unlock()
        continuation?.resume(with: result)
        if cancelOperation { operation?.cancel() }
    }

    // MARK: Private

    private let lock = NSLock()
    private var finished = false
    private var continuation: CheckedContinuation<T, Error>?
    private var operation: Task<(), Never>?
}
