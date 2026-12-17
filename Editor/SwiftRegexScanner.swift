import Foundation

/// Swift SE-0354 delimiter recognition. The pattern's validity is left to Swift.
struct SwiftRegexScanner {
    let units: [UInt16]
    // Index a potential closing line once even for a file full of unfinished
    // multiline openers. Each entry stores the end of the delimiter.
    private var noSingleEndBefore: [Int: Int] = [:]
    private var closers: [Int: [Int]]?
    init(_ units: [UInt16]) { self.units = units }

    private func at(_ index: Int) -> UInt16 {
        index >= 0 && index < units.count ? units[index] : 0
    }
    private func space(_ c: UInt16) -> Bool { c == 32 || c == 9 }
    private func newline(_ c: UInt16) -> Bool { c == 10 || c == 13 }

    private func expressionPosition(_ slash: Int, tokens: [SyntaxHighlighter.Token]) -> Bool {
        var j = slash, token = tokens.count
        // Skip comments as units, preserving the boundary after a string or
        // another regex, even when its contents look like an operator.
        while j > 0 {
            if token > 0, NSMaxRange(tokens[token - 1].range) == j {
                token -= 1
                guard tokens[token].kind == .comment else { return false }
                j = tokens[token].range.location
            } else if space(at(j - 1)) { j -= 1 }
            else { break }
        }
        if j == 0 || newline(at(j - 1)) { return true }
        switch at(j - 1) {
        case 40, 91, 123, 44, 58, 59: return true // ([{,:;
        case 33, 37, 38, 42, 43, 45, 47, 60...63, 94, 124, 126:
            if j < slash { return true }
            // Adjacent infix operators, e.g. a+/b/, remain operators.
            while j > 0 {
                switch at(j - 1) {
                case 33, 37, 38, 42, 43, 45, 47, 60...63, 94, 124, 126: j -= 1
                default: return space(at(j - 1)) || newline(at(j - 1)) || [40, 91, 123, 44, 58, 59].contains(at(j - 1))
                }
            }
            return true
        default:
            let end = j
            while j > 0 && (97...122).contains(at(j - 1)) { j -= 1 }
            guard end > j, end - j <= 6 else { return false }
            if j > 0 && !space(at(j - 1)) && !newline(at(j - 1)) && ![123, 59, 40].contains(at(j - 1)) { return false }
            switch String(decoding: units[j..<end], as: UTF16.self) {
            case "return", "throw", "case", "in", "try", "await", "yield", "if", "while", "guard": return true
            default: return false
            }
        }
    }

    private mutating func multilineEnd(after start: Int, hashes: Int) -> Int? {
        if closers == nil {
            var index = [Int: [Int]]()
            var j = start
            while j < units.count {
                if !newline(at(j)) { j += 1; continue }
                j += 1
                while space(at(j)) { j += 1 }
                guard at(j) == 47 else { continue }
                j += 1
                let begin = j
                while at(j) == 35 { j += 1 }
                if j > begin { index[j - begin, default: []].append(j) }
            }
            closers = index
        }
        guard let ends = closers?[hashes] else { return nil }
        var low = 0, high = ends.count
        while low < high {
            let mid = (low + high) / 2
            if ends[mid] <= start { low = mid + 1 } else { high = mid }
        }
        return low < ends.count ? ends[low] : nil
    }

    mutating func end(slash: Int, hashes: Int, tokens: [SyntaxHighlighter.Token]) -> Int? {
        var j = slash + 1
        if hashes > 0 {
            while space(at(j)) { j += 1 }
            if newline(at(j)) { return multilineEnd(after: j, hashes: hashes) }
            if slash < (noSingleEndBefore[hashes] ?? 0) { return nil }
        } else {
            guard !space(at(j)), expressionPosition(slash, tokens: tokens) else { return nil }
        }
        var depth = 0, classes = 0
        while j < units.count && !newline(at(j)) {
            let c = at(j)
            if c == 92 {
                if newline(at(j + 1)) { return nil }
                j += 2
                continue
            }
            if c == 47 {
                if hashes == 0 {
                    guard !space(at(j - 1)), at(j + 1) != 47, at(j + 1) != 42 else { return nil }
                    return j + 1
                }
                let first = j + 1
                j = first
                while at(j) == 35 { j += 1 }
                if j - first == hashes { return j }
                continue
            }
            if hashes == 0 {
                if c == 91 { classes += 1 }
                if c == 93 && classes > 0 { classes -= 1 }
                if classes == 0 {
                    if c == 40 { depth += 1 }
                    if c == 41 {
                        guard depth > 0 else { return nil }
                        depth -= 1
                    }
                }
            }
            j += 1
        }
        if hashes > 0 { noSingleEndBefore[hashes] = j }
        return nil
    }
}
