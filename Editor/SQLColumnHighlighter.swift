import Foundation

// INSERT column/value matching, inspired by zhgao/npp-sql-column-highlighter (MIT).
struct SQLColumnHighlighter {
    struct Match { let column: NSRange; let values: [NSRange] }

    static func match(_ text: String, position: Int, allowValue: Bool, isCancelled: () -> Bool = { false }) -> Match? {
        guard !isCancelled() else { return nil }
        let units = Array(text.utf16), n = units.count
        guard position >= 0, position <= n, n > 0 else { return nil }
        guard let (mask, lo, hi) = SQLLexer.scan(units, position: position, isCancelled: isCancelled) else { return nil }
        var i = 0, nextCheck = 0
        func interrupted(_ index: Int) -> Bool {
            guard index >= nextCheck else { return false }
            nextCheck = index + 4096
            return isCancelled()
        }
        let masked = String(decoding: mask[lo..<hi], as: UTF16.self) as NSString
        let whole = NSRange(location: 0, length: masked.length)
        guard let insert = try? NSRegularExpression(pattern: #"\bINSERT(?:\s+OR\s+(?:REPLACE|IGNORE|ABORT|FAIL|ROLLBACK)|\s+(?:LOW_PRIORITY|DELAYED|HIGH_PRIORITY|IGNORE))*\s+INTO\b"#, options: [.caseInsensitive]), let ins = insert.firstMatch(in: masked as String, range: whole) else { return nil }
        let start = lo + NSMaxRange(ins.range)
        guard let open = (start..<hi).first(where: { mask[$0] == 40 }) else { return nil }
        func close(_ open: Int) -> Int? {
            var depth = 0
            for j in open..<hi {
                if j % 4096 == 0 && isCancelled() { return nil }
                if mask[j] == 40 { depth += 1 }
                if mask[j] == 41 {
                    depth -= 1
                    if depth == 0 { return j }
                }
            }
            return nil
        }
        func split(_ a: Int, _ b: Int) -> [NSRange] {
            var out: [NSRange] = [], start = a, depth = 0
            func add(_ end: Int) {
                var x = start, y = end
                while x < y && SQLLexer.isWhitespace(mask[x]) { x += 1 }
                while y > x && SQLLexer.isWhitespace(mask[y - 1]) { y -= 1 }
                out.append(NSRange(location: x, length: y - x))
            }
            for j in a..<b {
                if j % 4096 == 0 && isCancelled() { return [] }
                if mask[j] == 40 { depth += 1 }
                if mask[j] == 41 { depth -= 1 }
                if mask[j] == 44 && depth == 0 { add(j); start = j + 1 }
            }
            add(b)
            return out
        }
        guard let end = close(open) else { return nil }
        let columns = split(open + 1, end)
        let afterColumns = end + 1 - lo
        let search = NSRange(location: afterColumns, length: masked.length - afterColumns)
        guard !columns.isEmpty, columns.allSatisfy({ $0.length > 0 }),
              let regex = try? NSRegularExpression(pattern: #"\s*(?:OVERRIDING\s+(?:SYSTEM|USER)\s+VALUE\s+)?VALUES?\b"#, options: [.caseInsensitive]),
              let values = regex.firstMatch(in: masked as String, options: .anchored, range: search) else { return nil }
        i = lo + NSMaxRange(values.range)
        let column = columns.firstIndex { NSLocationInRange(position, $0) }
        guard column != nil || allowValue else { return nil }
        var hits: [NSRange] = []
        nextCheck = i
        while i < hi {
            if interrupted(i) { return nil }
            while i < hi && SQLLexer.isWhitespace(mask[i]) {
                if interrupted(i) { return nil }
                i += 1
            }
            guard i < hi, mask[i] == 40, let e = close(i) else { break }
            let row = split(i + 1, e)
            if row.count == columns.count && row.allSatisfy({ $0.length > 0 }) {
                if let column { hits.append(row[column]) }
                else if let index = row.firstIndex(where: { NSLocationInRange(position, $0) }) {
                    return Match(column: columns[index], values: [row[index]])
                }
            }
            i = e + 1
            while i < hi && SQLLexer.isWhitespace(mask[i]) {
                if interrupted(i) { return nil }
                i += 1
            }
            guard i < hi && mask[i] == 44 else { break }
            i += 1
        }
        if let column, !hits.isEmpty, !isCancelled() { return Match(column: columns[column], values: hits) }
        return nil
    }
}
