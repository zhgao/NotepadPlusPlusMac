import Foundation
import CryptoKit

struct FileSearchHit {
    let url: URL
    let line: Int
    let preview: String
    let range: NSRange
    let digest: Data
    var preferred: TextFileCodec.Format? = nil
}
struct FileSearchReport {
    var hits: [FileSearchHit] = []
    var scanned = 0
    var skipped = 0
    var filtered = 0
    var truncated = false
    var cancelled = false
}
enum FilesSearch {
    static func digest(_ text: String) -> Data { Data(SHA256.hash(data: Data(text.utf8))) }
    static func canNavigate(_ hit: FileSearchHit, in text: String) -> Bool {
        let length = (text as NSString).length
        return hit.range.location != NSNotFound && hit.range.location <= length && hit.range.length <= length - hit.range.location && digest(text) == hit.digest
    }
    static func search(directory: URL, query: String, options: SearchOptions, recursive: Bool, cancellation: SearchCancellation, fileFilter: String = "*", includeHiddenFolders: Bool = false, openDocuments: [URL: String] = [:], maxFileBytes: Int = 5_000_000, maxHits: Int = 10_000, preferred: TextFileCodec.Format? = nil) throws -> FileSearchReport {
        let regex = try SearchEngine.expression(query, options: options)
        let filter = try FileNameFilter(fileFilter)
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .isDirectoryKey, .isHiddenKey, .fileSizeKey]
        var report = FileSearchReport()
        var enumerationOptions: FileManager.DirectoryEnumerationOptions = [.skipsPackageDescendants]
        if !includeHiddenFolders || !recursive { enumerationOptions.insert(.skipsHiddenFiles) }
        guard let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: keys, options: enumerationOptions, errorHandler: { _, _ in report.skipped += 1; return true }) else { throw CocoaError(.fileReadUnknown) }
        for case let url as URL in enumerator {
            if cancellation.isCancelled { report.cancelled = true; break }
            do {
                let info = try url.resourceValues(forKeys: Set(keys))
                if info.isSymbolicLink == true { if info.isDirectory == true { enumerator.skipDescendants() }; report.skipped += 1; continue }
                if info.isDirectory == true {
                    if !recursive || filter.excludesFolder(url.lastPathComponent, atRoot: enumerator.level == 1) {
                        enumerator.skipDescendants()
                    }
                    continue
                }
                if info.isHidden == true || url.lastPathComponent.hasPrefix(".") { continue }
                if info.isRegularFile == true && !filter.matches(url.lastPathComponent) { report.filtered += 1; continue }
                guard info.isRegularFile == true, let size = info.fileSize, size <= maxFileBytes else { report.skipped += 1; continue }
                let text: String
                let diskFormat: TextFileCodec.Format?
                if !openDocuments.isEmpty, let buffer = openDocuments[url.standardizedFileURL.resolvingSymlinksInPath()] {
                    guard buffer.utf8.count <= maxFileBytes else { report.skipped += 1; continue }
                    text = buffer
                    diskFormat = nil
                } else {
                    let data = try Data(contentsOf: url)
                    guard data.count <= maxFileBytes, let decoded = TextFileCodec.read(data, preferred: preferred) else { report.skipped += 1; continue }
                    text = decoded.0
                    diskFormat = preferred
                }
                guard !text.utf16.contains(0) else { report.skipped += 1; continue }
                report.scanned += 1
                let ns = text as NSString
                var metrics: TextMetrics?, fingerprint: Data?
                let range = NSRange(location: 0, length: ns.length)
                regex.enumerateMatches(in: text, range: range) { match, _, stop in
                    if cancellation.isCancelled { report.cancelled = true; stop.pointee = true; return }
                    guard let match else { return }
                    guard report.hits.count < maxHits else { report.truncated = true; stop.pointee = true; return }
                    if metrics == nil { metrics = TextMetrics(text); fingerprint = digest(text) }
                    guard let metrics, let fingerprint else { stop.pointee = true; return }
                    let line = metrics.lineNumber(at: match.range.location)
                    let lineRange = ns.lineRange(for: NSRange(location: min(match.range.location, ns.length), length: 0))
                    let preview = ns.substring(with: lineRange).trimmingCharacters(in: .newlines)
                    report.hits.append(FileSearchHit(url: url, line: line, preview: String(preview.prefix(300)), range: match.range, digest: fingerprint, preferred: diskFormat))
                }
                if report.cancelled || report.truncated { break }
            } catch { report.skipped += 1 }
        }
        return report
    }
}
