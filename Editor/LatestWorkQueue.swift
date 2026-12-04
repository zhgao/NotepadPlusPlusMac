import Foundation

// Keeps at most one pending job while an earlier job is running. The caller
// must still reject stale results because a running job cannot be interrupted.
final class LatestWorkQueue {
    private struct Job { let deadline: DispatchTime; let action: () -> Void }
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "notepadmac.latest-work", qos: .userInitiated)
    private var pending: Job?
    private var scheduled = false

    func submit(after delay: TimeInterval, action: @escaping () -> Void) {
        lock.lock(); defer { lock.unlock() }
        pending = Job(deadline: .now() + max(0, delay), action: action)
        if !scheduled { scheduled = true; enqueueLocked() }
    }
    func invalidate() { lock.lock(); pending = nil; lock.unlock() }
    private func enqueueLocked() {
        guard let job = pending else { scheduled = false; return }
        queue.asyncAfter(deadline: job.deadline) { [weak self] in self?.drain() }
    }
    private func drain() {
        lock.lock()
        guard let job = pending else { scheduled = false; lock.unlock(); return }
        if job.deadline.uptimeNanoseconds > DispatchTime.now().uptimeNanoseconds { enqueueLocked(); lock.unlock(); return }
        pending = nil; lock.unlock()
        job.action()
        lock.lock(); enqueueLocked(); lock.unlock()
    }
}
