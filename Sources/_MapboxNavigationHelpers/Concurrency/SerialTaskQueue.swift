import Foundation

/// Executes enqueued async tasks one at a time, each waiting for the previous to finish.
///
/// Tasks run in the order ``enqueue(_:)`` is called. The call is synchronous, so the caller's place in line is taken
/// before it returns, from any thread.
public final class SerialTaskQueue: Sendable {
    private let currentTask = UnfairLocked<Task<Void, Never>?>(nil)

    public init() {}

    public func enqueue(_ body: @escaping @Sendable () async -> Void) {
        currentTask.mutate { currentTask in
            let previous = currentTask
            currentTask = Task {
                await previous?.value
                await body()
            }
        }
    }
}
