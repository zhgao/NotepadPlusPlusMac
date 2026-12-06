import Foundation

enum OpenDocumentSearch {
    struct Hit {
        let document: Int
        let range: NSRange
    }
    struct Scan {
        let matches: [[NSRange]]
        let total: Int
    }
    static func scan(_ texts: [String], query: String, options: SearchOptions, current: Int, selection: NSRange, backwards: Bool, lastZero: NSRange?, cancellation: SearchCancellation) throws -> Scan {
        let expression = try SearchEngine.expression(query, options: options)
        var candidates = Array(repeating: [NSRange](), count: texts.count)
        var total = 0
        for (index, text) in texts.enumerated() {
            if cancellation.isCancelled { break }
            var first: NSRange?, last: NSRange?, local: NSRange?
            expression.enumerateMatches(in: text, options: [.reportProgress], range: NSRange(text.startIndex..., in: text)) { match, _, stop in
                if cancellation.isCancelled { stop.pointee = true; return }
                guard let match else { return }
                let range = match.range
                total += 1
                if first == nil { first = range }
                last = range
                if index == current && range != lastZero {
                    if backwards && NSMaxRange(range) <= selection.location { local = range }
                    if !backwards && local == nil && range.location >= NSMaxRange(selection) { local = range }
                }
            }
            candidates[index] = [first, local, last].compactMap { $0 }.sorted {
                $0.location < $1.location
            }
        }
        return Scan(matches: candidates, total: total)
    }
    static func next(_ matches: [[NSRange]], current: Int, selection: NSRange, backwards: Bool, lastZero: NSRange?) -> Hit? {
        guard matches.indices.contains(current) else { return nil }
        let local = matches[current].filter { range in
            if range == lastZero { return false }
            return backwards ? NSMaxRange(range) <= selection.location : range.location >= NSMaxRange(selection)
        }
        if let range = backwards ? local.last : local.first {
            return Hit(document: current, range: range)
        }
        if matches.count > 1 {
            for step in 1..<matches.count {
                let index = (current + (backwards ? -step : step) + matches.count) % matches.count
                if let range = backwards ? matches[index].last : matches[index].first {
                    return Hit(document: index, range: range)
                }
            }
        }
        guard let range = backwards ? matches[current].last : matches[current].first else { return nil }
        return Hit(document: current, range: range)
    }
}
