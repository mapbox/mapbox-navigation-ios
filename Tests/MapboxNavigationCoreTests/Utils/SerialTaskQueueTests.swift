import _MapboxNavigationHelpers
import XCTest

final class SerialTaskQueueTests: XCTestCase {
    private let timeout: TimeInterval = 5
    private let tasksCount = 200

    func testRunsTasksInTheOrderTheyAreEnqueued() async {
        let queue = SerialTaskQueue()
        let executed = UnfairLocked<[Int]>([])
        let finished = expectation(description: "all tasks finished")
        finished.expectedFulfillmentCount = tasksCount

        for index in 0..<tasksCount {
            queue.enqueue {
                // Give later tasks a chance to overtake if the queue did not hold them back.
                await Task.yield()
                executed.mutate { $0.append(index) }
                finished.fulfill()
            }
        }

        await fulfillment(of: [finished], timeout: timeout)
        XCTAssertEqual(executed.read(), Array(0..<tasksCount))
    }

    func testRunsOneTaskAtATime() async {
        let queue = SerialTaskQueue()
        let running = UnfairLocked(0)
        let overlapped = UnfairLocked(false)
        let finished = expectation(description: "all tasks finished")
        finished.expectedFulfillmentCount = tasksCount

        for _ in 0..<tasksCount {
            queue.enqueue {
                if running.mutate({ $0 += 1; return $0 }) > 1 {
                    overlapped.update(true)
                }
                await Task.yield()
                running.mutate { $0 -= 1 }
                finished.fulfill()
            }
        }

        await fulfillment(of: [finished], timeout: timeout)
        XCTAssertFalse(overlapped.read())
    }

    func testRunsEveryTaskOnceWhenEnqueuedFromSeveralThreads() async {
        let queue = SerialTaskQueue()
        let tasksCount = tasksCount
        let running = UnfairLocked(0)
        let overlapped = UnfairLocked(false)
        let executed = UnfairLocked<[Int]>([])
        let finished = expectation(description: "all tasks finished")
        finished.expectedFulfillmentCount = tasksCount

        DispatchQueue.global().async {
            DispatchQueue.concurrentPerform(iterations: tasksCount) { index in
                queue.enqueue {
                    if running.mutate({ $0 += 1; return $0 }) > 1 {
                        overlapped.update(true)
                    }
                    await Task.yield()
                    executed.mutate { $0.append(index) }
                    running.mutate { $0 -= 1 }
                    finished.fulfill()
                }
            }
        }

        await fulfillment(of: [finished], timeout: timeout)
        XCTAssertFalse(overlapped.read())
        XCTAssertEqual(executed.read().sorted(), Array(0..<tasksCount))
    }
}
