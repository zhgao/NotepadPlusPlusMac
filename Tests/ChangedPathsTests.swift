import Foundation

@main struct ChangedPathsTests {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let files = (0..<4).map { root.appendingPathComponent("日志 \($0).txt") }
        for url in files { try Data("old".utf8).write(to: url) }
        var batches = [Set<String>]()
        let watcher = FileSystemWatcher(auditInterval: .milliseconds(80), openWatch: { _ in -1 }, onPathsChanged: { paths in
            DispatchQueue.main.async { batches.append(paths) }
        })
        defer { watcher.stop() }
        func expect(_ indices: [Int]) {
            let deadline = Date().addingTimeInterval(5)
            while batches.isEmpty && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
            precondition(batches.count == 1 && batches.removeFirst() == Set(indices.map { files[$0].standardizedFileURL.path }))
        }
        watcher.setFiles(files)
        expect([0, 1, 2, 3])
        try Data("new".utf8).write(to: files[0], options: .atomic)
        expect([0])
        try fm.removeItem(at: files[1])
        try Data("longer".utf8).write(to: files[2])
        expect([1, 2])
        try Data("old".utf8).write(to: files[1])
        expect([1])
        let source = Data([0xff, 0xfe, 65, 0])
        try (source + Data([66, 0])).write(to: files[3])
        let result = LogMonitor.read(files[3], target: files[3].resolvingSymlinksInPath(), stamp: nil, bytes: source, format: .utf16LE)
        guard case .content(_, _, "B", true, _) = result else { fatalError("UTF-16 append") }
    }
}
