import Foundation

@main struct Tests {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("original.txt"), other = root.appendingPathComponent("other.txt"), alias = root.appendingPathComponent("link.txt")
        let original = Data("before".utf8); try original.write(to: file); try original.write(to: other)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: file)
        let canonical = file.standardizedFileURL.resolvingSymlinksInPath()
        let recovered = RecoveryDocument(originalPath: alias.path, text: "edited", originalTargetPath: canonical.path, originalBytes: original, format: "utf8", language: "SQL", cursor: 2)
        guard let target = RecoveryBinding.target(for: recovered, openTargets: []) else { fatalError("Expected original target") }
        precondition(target.canonical == canonical && target.baseline == original && target.format == .utf8)
        precondition(RecoveryBinding.target(for: recovered, openTargets: [canonical]) == nil)
        let legacy = RecoveryDocument(originalPath: alias.path, text: "legacy")
        precondition(RecoveryBinding.target(for: legacy, openTargets: []) == nil)
        let badFormat = RecoveryDocument(originalPath: alias.path, text: "edited", originalTargetPath: canonical.path, originalBytes: original, format: "unsupported")
        precondition(RecoveryBinding.target(for: badFormat, openTargets: []) == nil)
        let relative = RecoveryDocument(originalPath: "relative.txt", text: "edited", originalTargetPath: canonical.path, originalBytes: original, format: "utf8")
        precondition(RecoveryBinding.target(for: relative, openTargets: []) == nil)
        try Data("external change".utf8).write(to: file)
        let status = try FileChangeCheck.check(url: target.canonical, original: target.baseline); precondition(status == .modified)
        try FileManager.default.removeItem(at: alias); try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: other)
        precondition(RecoveryBinding.target(for: recovered, openTargets: []) == nil)
        try FileManager.default.removeItem(at: other)
        precondition(RecoveryBinding.target(for: recovered, openTargets: []) == nil)
        print("Recovery binding safety tests passed")
    }
}
