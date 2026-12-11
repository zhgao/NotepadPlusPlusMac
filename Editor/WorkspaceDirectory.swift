import Foundation

enum WorkspaceDirectory {
    enum Failure: LocalizedError { case directoryLink
        var errorDescription: String? { "目录符号链接暂不展开" }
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
    static func children(at url: URL, showHidden: Bool, cancellation: SearchCancellation) throws -> [Entry] {
        guard !cancellation.isCancelled else { throw CancellationError() }
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attributes[.type] as? FileAttributeType != .typeSymbolicLink else { throw Failure.directoryLink }
        guard attributes[.type] as? FileAttributeType == .typeDirectory else { throw CocoaError(.fileReadUnknown) }
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isHiddenKey]
        let urls = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(keys), options: showHidden ? [] : [.skipsHiddenFiles])
        var entries: [Entry] = []
        for (index, child) in urls.enumerated() {
            if index % 128 == 0 && cancellation.isCancelled { throw CancellationError() }
            let info = try? child.resourceValues(forKeys: keys)
            if !showHidden && (child.lastPathComponent.hasPrefix(".") || info?.isHidden == true) { continue }
            let kind: Kind = info?.isSymbolicLink == true ? .symbolicLink : (info?.isDirectory == true ? .folder : .file)
            entries.append(Entry(url: child.standardizedFileURL, name: child.lastPathComponent, kind: kind))
        }
        guard !cancellation.isCancelled else { throw CancellationError() }
        return entries.sorted { first, second in
            if (first.kind == .folder) != (second.kind == .folder) { return first.kind == .folder }
            let result = first.name.localizedStandardCompare(second.name)
            return result == .orderedSame ? first.url.path < second.url.path : result == .orderedAscending
        }
    }
}
