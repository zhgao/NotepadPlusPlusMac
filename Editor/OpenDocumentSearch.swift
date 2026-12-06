import Foundation

enum OpenDocumentSearch {
    struct Hit {
        let document: Int
        let range: NSRange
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
