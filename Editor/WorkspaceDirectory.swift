import Foundation

enum WorkspaceDirectory {
    enum Failure: LocalizedError { case directoryLink, tooLarge
        var errorDescription: String? {
            switch self {
            case .directoryLink: return "目录符号链接暂不展开"
            case .tooLarge: return "目录过大，请单独展开"
            }
        }
    }
    enum Kind { case folder, file, symbolicLink }
    struct Entry { let url: URL; let name: String; let kind: Kind }
    static func roots(_ urls: [URL]) -> [URL] {
        var seen: Set<String> = []
        return urls.filter(\.isFileURL).map { URL(fileURLWithPath: $0.standardizedFileURL.path, isDirectory: true) }.filter { seen.insert($0.path).inserted }
    }
    static func relativeComponents(of file: URL, in root: URL) -> [String]? {
        guard file.isFileURL, root.isFileURL else { return nil }
        let path = file.standardizedFileURL.pathComponents, parent = root.standardizedFileURL.pathComponents
        guard path.starts(with: parent) else { return nil }
        return Array(path.dropFirst(parent.count))
    }
    static func children(at url: URL, showHidden: Bool, cancellation: SearchCancellation, limit: Int? = nil) throws -> [Entry] {
        guard !cancellation.isCancelled else { throw CancellationError() }
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attributes[.type] as? FileAttributeType != .typeSymbolicLink else { throw Failure.directoryLink }
        guard attributes[.type] as? FileAttributeType == .typeDirectory else { throw CocoaError(.fileReadUnknown) }
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isHiddenKey]
        var options: FileManager.DirectoryEnumerationOptions = [.skipsSubdirectoryDescendants]
        if !showHidden { options.insert(.skipsHiddenFiles) }
        var failure: Error?
        guard let urls = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys),
            options: options, errorHandler: { _, error in failure = error; return false }) else {
            throw CocoaError(.fileReadUnknown)
        }
        var entries: [Entry] = []
        for case let child as URL in urls {
            if cancellation.isCancelled { throw CancellationError() }
            if let limit, entries.count >= limit { throw Failure.tooLarge }
            let info = try? child.resourceValues(forKeys: keys)
            if !showHidden && (child.lastPathComponent.hasPrefix(".") || info?.isHidden == true) { continue }
            let kind: Kind = info?.isSymbolicLink == true ? .symbolicLink : (info?.isDirectory == true ? .folder : .file)
            entries.append(Entry(url: child.standardizedFileURL, name: child.lastPathComponent, kind: kind))
        }
        guard !cancellation.isCancelled else { throw CancellationError() }
        if let failure { throw failure }
        return entries.sorted { first, second in
            if (first.kind == .folder) != (second.kind == .folder) { return first.kind == .folder }
            let result = first.name.localizedStandardCompare(second.name)
            return result == .orderedSame ? first.url.path < second.url.path : result == .orderedAscending
        }
    }
}
