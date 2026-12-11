import Foundation
final class WorkspaceEventCounter {
    private let lock = NSLock()
    private var count = 0
    func increment() { lock.lock(); count += 1; lock.unlock() }
    var value: Int { lock.lock(); defer { lock.unlock() }; return count }
}
@main struct Tests {
    static func wait(_ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(8)
        while !condition() && Date() < deadline { Thread.sleep(forTimeInterval: 0.01) }
        precondition(condition(), "Workspace monitor event was not delivered")
    }
    static func main() throws {
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let root = parent.appendingPathComponent("watched"), neighbour = parent.appendingPathComponent("neighbour")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: parent) }
        let counter = WorkspaceEventCounter(), monitor = WorkspaceDirectoryMonitor { counter.increment() }
        monitor.setDirectories([root])
        for index in 0..<20 where counter.value == 0 {
            try Data("x".utf8).write(to: root.appendingPathComponent("file\(index)"))
            Thread.sleep(forTimeInterval: 0.1)
        }
        wait { counter.value > 0 }
        Thread.sleep(forTimeInterval: 1.2)
        let before = counter.value
        try FileManager.default.createDirectory(at: neighbour, withIntermediateDirectories: false)
        Thread.sleep(forTimeInterval: 0.5)
        precondition(counter.value == before, "A neighbour-only event refreshed the workspace")
        try FileManager.default.removeItem(at: root)
        wait { counter.value > before }
        let removed = counter.value
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        wait { counter.value > removed }
        let child = root.appendingPathComponent("child")
        let expanded = counter.value
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: false)
        monitor.setDirectories([root, child])
        wait { counter.value > expanded }
        monitor.setDirectories([])
        print("Relevant changes, neighbour filtering, root recreation and watch-set changes with pending parent events passed")
    }
}
