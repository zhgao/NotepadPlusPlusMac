import Foundation

final class SearchCancellation {
    private let lock = NSLock(); private var value = false
    func cancel() { lock.lock(); value = true; lock.unlock() }
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return value }
}

struct SearchOptions: Equatable {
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

extension SearchEngine {
    struct Navigation {
        let count: Int
        let ranges: [NSRange]
        var reusable: Bool { count == ranges.count }

        // Matches are ordered and non-overlapping, so both starts and ends
        // are monotonic. Keep the original wrap and zero-length semantics.
        func next(selection: NSRange, backwards: Bool, lastZero: NSRange?) -> NSRange? {
            var low = 0, high = ranges.count
            while low < high {
                let middle = low + (high - low) / 2
                let range = ranges[middle]
                let before = backwards ? NSMaxRange(range) <= selection.location : range.location < NSMaxRange(selection)
                if before { low = middle + 1 } else { high = middle }
            }
            var index = backwards ? low - 1 : low
            if ranges.indices.contains(index), ranges[index].length == 0, ranges[index] == lastZero {
                index += backwards ? -1 : 1
            }
            if ranges.indices.contains(index) { return ranges[index] }
            return backwards ? ranges.last : ranges.first
        }
    }

    static func navigation(_ text: String, query: String, options: SearchOptions, selection: NSRange,
                           lastZero: NSRange?, cancellation: SearchCancellation, limit: Int = 250_000) throws -> Navigation {
        let regex = try expression(query, options: options)
        guard !cancellation.isCancelled else { throw CancellationError() }
        var ranges = [NSRange](), count = 0
        var first: NSRange?, last: NSRange?, previous: NSRange?, next: NSRange?
        let end = NSMaxRange(selection)
        regex.enumerateMatches(in: text, options: .reportProgress, range: NSRange(location: 0, length: text.utf16.count)) { match, flags, stop in
            if (count % 256 == 0 || flags.contains(.progress)) && cancellation.isCancelled {
                stop.pointee = true
                return
            }
            guard let range = match?.range else { return }
            count += 1
            if count <= limit { ranges.append(range) }
            else if !ranges.isEmpty { ranges = [] }
            if first == nil { first = range }
            last = range
            if range.length == 0 && range == lastZero { return }
            if NSMaxRange(range) <= selection.location { previous = range }
            if next == nil && range.location >= end { next = range }
        }
        guard !cancellation.isCancelled else { throw CancellationError() }
        if count > limit {
            // Dense results only retain the neighbours for this selection and
            // the wrap targets. Never reuse this subset at a different caret.
            for range in [first, previous, next, last].compactMap({ $0 }) where ranges.last != range {
                ranges.append(range)
            }
        }
        return Navigation(count: count, ranges: ranges)
    }
}
