import Foundation

@main struct Tests {
    static func main() {
        let worker = LatestWorkQueue(), started = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0), finished = DispatchSemaphore(value: 0)
        let lock = NSLock(); var executed: [Int] = []
        worker.submit(after: 0) { started.signal(); _ = release.wait(timeout: .now() + 2) }
        precondition(started.wait(timeout: .now() + 2) == .success)
        for i in 0..<100 { worker.submit(after: 0) { lock.lock(); executed.append(i); lock.unlock(); finished.signal() } }
        release.signal(); precondition(finished.wait(timeout: .now() + 2) == .success)
        lock.lock(); let values = executed; lock.unlock(); precondition(values == [99])
        let cancelled = DispatchSemaphore(value: 0)
        worker.submit(after: 0.1) { cancelled.signal() }; worker.invalidate()
        precondition(cancelled.wait(timeout: .now() + 0.3) == .timedOut)
        let next = DispatchSemaphore(value: 0); worker.submit(after: 0) { next.signal() }
        precondition(next.wait(timeout: .now() + 2) == .success)
        print("Latest work queue tests passed")
    }
}
