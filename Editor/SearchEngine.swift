import Foundation

final class SearchCancellation {
    private let lock = NSLock(); private var value = false
    func cancel() { lock.lock(); value = true; lock.unlock() }
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return value }
}

struct SearchOptions {
    var regex = false
    var caseSensitive = false
    var wholeWord = false
}

enum SearchEngine {
    enum SearchError: LocalizedError {
        case empty
        var errorDescription: String? { "请输入查找内容。" }
    }
    static func expression(_ query: String, options: SearchOptions) throws -> NSRegularExpression {
        guard !query.isEmpty else { throw SearchError.empty }
        var pattern = options.regex ? query : NSRegularExpression.escapedPattern(for: query)
        if options.wholeWord { pattern = "(?<![\\p{L}\\p{N}_])(?:\(pattern))(?![\\p{L}\\p{N}_])" }
        return try NSRegularExpression(pattern: pattern, options: options.caseSensitive ? [] : [.caseInsensitive])
    }
    static func matches(_ text: String, query: String, options: SearchOptions, cancellation: SearchCancellation? = nil) throws -> [NSTextCheckingResult] {
        let regex = try expression(query, options: options)
        let range = NSRange(location: 0, length: (text as NSString).length)
        guard let cancellation else { return regex.matches(in: text, range: range) }
        guard !cancellation.isCancelled else { return [] }
        var results: [NSTextCheckingResult] = []
        regex.enumerateMatches(in: text, options: [.reportProgress], range: range) { match, _, stop in
            if cancellation.isCancelled {
                stop.pointee = true
                return
            }
            if let match { results.append(match) }
        }
        return results
    }
    static func next(_ matches: [NSTextCheckingResult], selection: NSRange, backwards: Bool, lastZero: NSRange?) -> NSRange? {
        guard !matches.isEmpty else { return nil }
        if backwards {
            let candidates = matches.filter { NSMaxRange($0.range) <= selection.location && !($0.range.length == 0 && $0.range == lastZero) }
            return (candidates.last ?? matches.last)?.range
        }
        let candidates = matches.filter { $0.range.location >= NSMaxRange(selection) && !($0.range.length == 0 && $0.range == lastZero) }
        return (candidates.first ?? matches.first)?.range
    }
    static func replaceAll(_ text: String, query: String, replacement: String, options: SearchOptions) throws -> (String, Int) {
        let regex = try expression(query, options: options), range = NSRange(location: 0, length: (text as NSString).length)
        let count = regex.numberOfMatches(in: text, range: range)
        let template = options.regex ? replacement : NSRegularExpression.escapedTemplate(for: replacement)
        return (regex.stringByReplacingMatches(in: text, range: range, withTemplate: template), count)
    }
}
