import Foundation

@main struct Tests {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let sub = root.appendingPathComponent("sub"); try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: false)
        try Data("中文 Cat\r\ncat 中文\n".utf8).write(to: root.appendingPathComponent("a.txt"))
        try TextFileCodec.encode("cat 中文\r", format: .utf16LE)!.write(to: sub.appendingPathComponent("b.txt"))
        try Data([0, 1, 2, 99, 97, 116]).write(to: root.appendingPathComponent("binary"))
        try Data("cat".utf8).write(to: root.appendingPathComponent(".hidden"))
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("link"), withDestinationURL: sub)
        let cancel = SearchCancellation(), opts = SearchOptions(regex: false, caseSensitive: false, wholeWord: true)
        let all = try FilesSearch.search(directory: root, query: "cat", options: opts, recursive: true, cancellation: cancel)
        precondition(all.hits.count == 3 && all.scanned == 2 && all.skipped >= 2)
        let a = all.hits.filter { $0.url.lastPathComponent == "a.txt" }; precondition(a.map(\.line) == [1, 2])
        precondition(FilesSearch.canNavigate(a[0], in: "中文 Cat\r\ncat 中文\n"))
        precondition(!FilesSearch.canNavigate(a[0], in: "中文 Dog\r\ncat 中文\n"))
        precondition(all.hits.contains { $0.url.lastPathComponent == "b.txt" && $0.preview == "cat 中文" })
        let editedURL = root.appendingPathComponent("a.txt").standardizedFileURL.resolvingSymlinksInPath()
        let edited = "草稿\nnewword"
        let draft = try FilesSearch.search(directory: root, query: "newword", options: opts, recursive: true, cancellation: cancel, openDocuments: [editedURL: edited])
        precondition(draft.hits.count == 1 && draft.hits[0].line == 2 && FilesSearch.canNavigate(draft.hits[0], in: edited))
        let oldTerm = try FilesSearch.search(directory: root, query: "cat", options: opts, recursive: true, cancellation: cancel, openDocuments: [editedURL: edited])
        precondition(oldTerm.hits.count == 1 && oldTerm.hits[0].url.lastPathComponent == "b.txt")
        let disk = try String(contentsOf: editedURL, encoding: .utf8)
        precondition(disk.contains("Cat") && !FilesSearch.canNavigate(draft.hits[0], in: disk))
        let shallow = try FilesSearch.search(directory: root, query: "cat", options: opts, recursive: false, cancellation: cancel)
        precondition(shallow.hits.count == 2)
        try Data("cat".utf8).write(to: root.appendingPathComponent("README"))
        try Data("cat".utf8).write(to: root.appendingPathComponent("script.SQL"))
        let sqlOnly = try FilesSearch.search(directory: root, query: "cat", options: opts, recursive: true, cancellation: cancel, fileFilter: " *.sql ; *.LOG ")
        precondition(sqlOnly.hits.count == 1 && sqlOnly.hits[0].url.lastPathComponent == "script.SQL" && sqlOnly.filtered >= 3)
        let excluded = try FilesSearch.search(directory: root, query: "cat", options: opts, recursive: true, cancellation: cancel, fileFilter: "!*.TXT")
        precondition(Set(excluded.hits.map { $0.url.lastPathComponent }) == ["README", "script.SQL"])
        let mixed = try FileNameFilter("!b.txt;*.txt")
        precondition(mixed.matches("A.TXT") && !mixed.matches("B.txt") && !mixed.matches("script.sql"))
        let allNames = try FilesSearch.search(directory: root, query: "cat", options: opts, recursive: true, cancellation: cancel, fileFilter: "*.*")
        precondition(allNames.hits.contains { $0.url.lastPathComponent == "README" })
        let literalBrackets = try FileNameFilter("file?.[txt]")
        precondition(literalBrackets.matches("file1.[txt]") && !literalBrackets.matches("file1.txt"))
        let limited = try FilesSearch.search(directory: root, query: "cat", options: opts, recursive: true, cancellation: cancel, maxHits: 1)
        precondition(limited.hits.count == 1 && limited.truncated)
        for path in ["build", "sub/build", "sub/logs", "LOGfiles"] {
            let directory = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data("target".utf8).write(to: directory.appendingPathComponent("sample.sql"))
        }
        let directories = try FilesSearch.search(directory: root, query: "target", options: opts, recursive: true, cancellation: cancel, fileFilter: #"*.sql !\build !+\log*"#)
        precondition(directories.hits.map { $0.url.resolvingSymlinksInPath().path } == [sub.appendingPathComponent("build/sample.sql").resolvingSymlinksInPath().path], "hits: \(directories.hits.map { $0.url.path }), expected root: \(root.path)")
        let hidden = sub.appendingPathComponent(".cache")
        try FileManager.default.createDirectory(at: hidden, withIntermediateDirectories: false)
        for name in ["visible.sql", ".hidden.sql"] {
            try Data("cacheprobe".utf8).write(to: hidden.appendingPathComponent(name))
        }
        func cachedMatches(recursive: Bool = true, hidden: Bool = false, filter: String = "*") throws -> [String] {
            try FilesSearch.search(directory: root, query: "cacheprobe", options: opts, recursive: recursive, cancellation: cancel, fileFilter: filter, includeHiddenFolders: hidden).hits.map { $0.url.lastPathComponent }
        }
        let normal = try cachedMatches(), enabled = try cachedMatches(hidden: true)
        let shallowHidden = try cachedMatches(recursive: false, hidden: true)
        let skipped = try cachedMatches(hidden: true, filter: #"!+\.cache"#)
        precondition(normal.isEmpty && enabled == ["visible.sql"] && shallowHidden.isEmpty && skipped.isEmpty)
        for (name, encoding) in [("little", String.Encoding.utf16LittleEndian), ("big", .utf16BigEndian)] {
            try "SELECT 1\r\nSELECT 中文".data(using: encoding)!.write(to: root.appendingPathComponent(name + ".qry"))
        }
        let hits = try FilesSearch.search(directory: root, query: "中文", options: opts, recursive: false, cancellation: cancel, fileFilter: "*.qry").hits
        precondition(hits.count == 2 && hits.allSatisfy { $0.line == 2 && $0.preview == "SELECT 中文" })
        cancel.cancel(); let stopped = try FilesSearch.search(directory: root, query: "cat", options: opts, recursive: true, cancellation: cancel)
        precondition(stopped.cancelled && stopped.hits.isEmpty)
        do { _ = try FilesSearch.search(directory: root, query: "(", options: SearchOptions(regex: true), recursive: true, cancellation: SearchCancellation()); fatalError("Invalid regex accepted") } catch {}
        print("Files search tests passed")
    }
}
