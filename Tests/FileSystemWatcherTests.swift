import Foundation
@main struct Tests {
    static func wait(_ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(5)
        while !condition() && Date() < deadline { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
        precondition(condition(), "Filesystem event was not delivered")
    }
    static func writeInPlace(_ value: String, to file: URL) throws {
        let handle = try FileHandle(forWritingTo: file)
        try handle.truncate(atOffset: 0); try handle.write(contentsOf: Data(value.utf8)); try handle.synchronize(); try handle.close()
    }
    static func main() throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent("watcher-" + UUID().uuidString)
        try manager.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: root) }
        let parent = root.appendingPathComponent("nested"), moved = root.appendingPathComponent("moved")
        try manager.createDirectory(at: parent, withIntermediateDirectories: false)
        let file = parent.appendingPathComponent("document.txt")
        try Data("initial".utf8).write(to: file)
        var events = 0
        let watcher = FileSystemWatcher { DispatchQueue.main.async { events += 1 } }
        defer { watcher.stop() }
        watcher.setFiles([file]); wait { events > 0 }
        func event(_ operation: () throws -> Void) rethrows {
            let before = events
            try operation()
            wait { events > before }
        }
        try event { try writeInPlace("in place", to: file) }
        try event { try Data("atomic".utf8).write(to: file, options: .atomic) }
        try event { try writeInPlace("replacement is watched", to: file) }
        try event { try manager.removeItem(at: file) }
        try event { try Data("recreated".utf8).write(to: file) }
        try event { try writeInPlace("recreated is watched", to: file) }
        try event { try manager.moveItem(at: parent, to: moved) }
        try event {
            try manager.createDirectory(at: parent, withIntermediateDirectories: false)
            try Data("new directory".utf8).write(to: file)
        }
        try event { try writeInPlace("new directory is watched", to: file) }
        let link = root.appendingPathComponent("link.txt"), target = moved.appendingPathComponent("document.txt")
        try manager.createSymbolicLink(at: link, withDestinationURL: file)
        let before = events; watcher.setFiles([link]); wait { events > before }
        try event {
            try manager.removeItem(at: link)
            try manager.createSymbolicLink(at: link, withDestinationURL: target)
        }
        try event { try writeInPlace("new link target is watched", to: target) }
        let beforeBurst = events
        var finished = false
        DispatchQueue.global().async {
            do {
                let handle = try FileHandle(forWritingTo: target)
                _ = try handle.seekToEnd()
                for _ in 0..<32 {
                    try handle.write(contentsOf: Data("x".utf8)); try handle.synchronize()
                    Thread.sleep(forTimeInterval: 0.05)
                }
                try handle.close()
                DispatchQueue.main.async { finished = true }
            } catch { preconditionFailure("Burst writer failed: \(error)") }
        }
        wait { events > beforeBurst }
        precondition(!finished, "Continuous writes postponed notifications until writing stopped")
        wait { finished }
        watcher.stop()
        let stopped = events
        try writeInPlace("after stop", to: target)
        let deadline = Date().addingTimeInterval(0.3)
        while Date() < deadline { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
        precondition(events == stopped)
        print("Live filesystem events, atomic replacement, deletion/recreation, parent replacement, symlink retarget and stop passed")
    }
}
