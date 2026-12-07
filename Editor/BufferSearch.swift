import Foundation

enum BufferSearch {
    struct Document {
        let id: UUID
        let title: String
        let text: String
    }
    struct Hit {
        let documentID: UUID
        let title: String
        let range: NSRange
        let line: Int
        let preview: String
        let digest: Data
    }
    struct Report {
        var hits: [Hit] = []
        var scanned = 0
        var cancelled = false
        var truncated = false
        var matchingDocuments: Int { Set(hits.map(\.documentID)).count }
    }
    static func canNavigate(_ hit: Hit, text: String) -> Bool {
        let length = (text as NSString).length
        return hit.range.location != NSNotFound && hit.range.location >= 0 && hit.range.length >= 0 && hit.range.location <= length && hit.range.length <= length - hit.range.location && FilesSearch.digest(text) == hit.digest
    }
    static func search(_ documents: [Document], query: String, options: SearchOptions, cancellation: SearchCancellation, maxHits: Int = 10_000) throws -> Report {
        let expression = try SearchEngine.expression(query, options: options)
        var report = Report()
        for document in documents {
            if cancellation.isCancelled { report.cancelled = true; break }
            report.scanned += 1
            let text = document.text as NSString
            var metrics: TextMetrics?, fingerprint: Data?
            expression.enumerateMatches(in: document.text, options: [.reportProgress], range: NSRange(location: 0, length: text.length)) { match, _, stop in
                if cancellation.isCancelled { report.cancelled = true; stop.pointee = true; return }
                guard let match else { return }
                guard report.hits.count < max(0, maxHits) else { report.truncated = true; stop.pointee = true; return }
                if metrics == nil { metrics = TextMetrics(document.text); fingerprint = FilesSearch.digest(document.text) }
                guard let metrics, let fingerprint else { return }
                let line = metrics.lineNumber(at: match.range.location)
                let lineStart = metrics.starts[line - 1]
                let lineEnd = line < metrics.starts.count ? metrics.starts[line] : text.length
                let previewStart = max(lineStart, match.range.location - 80)
                let previewEnd = min(lineEnd, previewStart + 300)
                let previewRange = text.rangeOfComposedCharacterSequences(for: NSRange(location: previewStart, length: previewEnd - previewStart))
                let preview = (previewStart > lineStart ? "…" : "") + text.substring(with: previewRange).trimmingCharacters(in: .newlines) + (previewEnd < lineEnd ? "…" : "")
                report.hits.append(Hit(documentID: document.id, title: document.title, range: match.range, line: line, preview: preview, digest: fingerprint))
            }
            if report.cancelled || report.truncated { break }
        }
        report.cancelled = report.cancelled || cancellation.isCancelled
        return report
    }
}
