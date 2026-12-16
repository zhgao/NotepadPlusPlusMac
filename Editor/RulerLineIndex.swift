import Foundation

// A short-lived view of line starts between an edit and the next full index.
// Both unchanged ends share the old array. Only the intervening lines are rescanned.
struct RulerLineIndex {
    private let base: TextMetrics
    private var prefix: Int
    private var suffix: Int
    private var replacement = [Int]()
    private var delta = 0

    init(_ metrics: TextMetrics) {
        base = metrics
        prefix = metrics.starts.count
        suffix = prefix
    }

    var count: Int { prefix + replacement.count + base.starts.count - suffix }
    var length: Int { base.length + delta }

    subscript(row: Int) -> Int {
        if row < prefix { return base.starts[row] }
        let local = row - prefix
        if local < replacement.count { return replacement[local] }
        return base.starts[suffix + local - replacement.count] + delta
    }

    func row(at offset: Int) -> Int {
        var low = 0, high = count
        while low < high {
            let mid = low + (high - low) / 2
            if self[mid] <= offset { low = mid + 1 } else { high = mid }
        }
        return max(0, low - 1)
    }

    // The prefix and suffix are expressed as unchanged character counts, so
    // successive edits can move either boundary without copying the line array.
    init?(base: TextMetrics, text: NSString, unchangedPrefix: Int, unchangedSuffix: Int) {
        guard unchangedPrefix >= 0, unchangedSuffix >= 0,
              unchangedPrefix + unchangedSuffix <= min(base.length, text.length) else { return nil }
        self.base = base
        delta = text.length - base.length
        // Include a character on each side to cover joining or splitting CRLF.
        prefix = base.lineNumber(at: max(0, unchangedPrefix - 1))
        suffix = base.lineNumber(at: base.length - unchangedSuffix)
        let begin = base.starts[prefix - 1]
        let end = suffix < base.starts.count ? base.starts[suffix] + delta : text.length
        guard end >= begin, end - begin <= 8192 else { return nil }
        let local = TextMetrics(text.substring(with: NSRange(location: begin, length: end - begin)))
        for start in local.starts.dropFirst() where start + begin < end || suffix == base.starts.count {
            replacement.append(start + begin)
        }
    }
}

struct PendingRulerEdits {
    let base: TextMetrics
    private var length: Int
    private var prefix: Int
    private var suffix: Int

    init(_ metrics: TextMetrics) {
        base = metrics
        length = metrics.length
        prefix = length
        suffix = length
    }

    mutating func record(_ edited: NSRange, delta: Int) -> Bool {
        length += delta
        guard edited.location >= 0, edited.length >= delta, NSMaxRange(edited) <= length else { return false }
        prefix = min(prefix, edited.location)
        suffix = min(suffix, length - NSMaxRange(edited))
        return true
    }

    func index(in text: NSString) -> RulerLineIndex? {
        guard length == text.length else { return nil }
        return RulerLineIndex(base: base, text: text, unchangedPrefix: prefix, unchangedSuffix: suffix)
    }
}
