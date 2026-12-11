import Foundation
@main struct Tests {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("folder"), hidden = root.appendingPathComponent(".secret"), link = root.appendingPathComponent("loop")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        for url in [root.appendingPathComponent("file10.sql"), root.appendingPathComponent("file2.sql"), hidden] { try Data("test".utf8).write(to: url) }
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: root)
        let rows = try WorkspaceDirectory.children(at: root, showHidden: false, cancellation: SearchCancellation())
        precondition(rows.map(\.name) == ["folder", "file2.sql", "file10.sql", "loop"])
        precondition(rows[0].kind == .folder && rows.last?.kind == .symbolicLink)
        let all = try WorkspaceDirectory.children(at: root, showHidden: true, cancellation: SearchCancellation())
        precondition(all.contains { $0.name == ".secret" })
        let roots = WorkspaceDirectory.roots([root, root.appendingPathComponent("x/.."), URL(string: "https://example.com")!])
        precondition(roots.map(\.path) == [root.standardizedFileURL.path])
        precondition(WorkspaceDirectory.relativeComponents(of: folder.appendingPathComponent("a.sql"), in: root) == ["folder", "a.sql"])
        precondition(WorkspaceDirectory.relativeComponents(of: root.appendingPathExtension("other"), in: root) == nil)
        do { _ = try WorkspaceDirectory.children(at: link, showHidden: true, cancellation: SearchCancellation()); preconditionFailure() } catch WorkspaceDirectory.Failure.directoryLink {}
        let linkRoot = WorkspaceDirectory.roots([link])[0]
        do { _ = try WorkspaceDirectory.children(at: linkRoot, showHidden: true, cancellation: SearchCancellation()); preconditionFailure() } catch WorkspaceDirectory.Failure.directoryLink {}
        let cancelled = SearchCancellation(); cancelled.cancel()
        do { _ = try WorkspaceDirectory.children(at: root, showHidden: true, cancellation: cancelled); preconditionFailure() } catch is CancellationError {}
        do { _ = try WorkspaceDirectory.children(at: root.appendingPathComponent("missing"), showHidden: true, cancellation: SearchCancellation()); preconditionFailure() } catch {}
        print("Folder-first natural ordering, hidden files, symlink loops, lexical root deduplication, bounded ancestry and cancelled reads passed")
    }
}
