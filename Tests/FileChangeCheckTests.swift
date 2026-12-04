import Foundation

@main struct Tests {
    static func main() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("document.txt")
        let original = Data("original".utf8)
        try original.write(to: file)
        let unchanged = try FileChangeCheck.check(url: file, original: original); precondition(unchanged == .unchanged)
        try Data("changed".utf8).write(to: file)
        let modified = try FileChangeCheck.check(url: file, original: original); precondition(modified == .modified)
        try FileManager.default.removeItem(at: file)
        let missing = try FileChangeCheck.check(url: file, original: original); precondition(missing == .missing)
        print("External file change checks passed")
    }
}
