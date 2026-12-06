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
        let firstObservation = try FileChangeCheck.observe(url: file, original: original)
        let repeated = try FileChangeCheck.observe(url: file, original: original)
        precondition(firstObservation.signature == repeated.signature)
        try Data("changed again".utf8).write(to: file)
        let nextObservation = try FileChangeCheck.observe(url: file, original: original)
        precondition(firstObservation.signature != nextObservation.signature)
        try FileManager.default.removeItem(at: file)
        let missing = try FileChangeCheck.check(url: file, original: original); precondition(missing == .missing)
        let targetA = dir.appendingPathComponent("target-a.txt"), targetB = dir.appendingPathComponent("target-b.txt"), link = dir.appendingPathComponent("link.txt")
        try original.write(to: targetA); try original.write(to: targetB)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: targetA)
        let destination = try FileSaveSafety.destination(for: link, expected: nil)
        try Data("updated".utf8).write(to: destination, options: .atomic)
        let updated = try Data(contentsOf: targetA); precondition(updated == Data("updated".utf8))
        let linkInfo = try FileManager.default.attributesOfItem(atPath: link.path)
        precondition(linkInfo[.type] as? FileAttributeType == .typeSymbolicLink)
        try FileManager.default.removeItem(at: link); try FileManager.default.createSymbolicLink(at: link, withDestinationURL: targetB)
        do { _ = try FileSaveSafety.destination(for: link, expected: destination); fatalError("Retargeted link was accepted") } catch FileSaveSafety.SaveError.targetChanged {}
        let untouched = try Data(contentsOf: targetB); precondition(untouched == original)
        print("External file change checks passed")
    }
}
