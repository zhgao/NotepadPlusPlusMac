import Foundation

// INSERT column/value matching, inspired by zhgao/npp-sql-column-highlighter (MIT).
struct SQLColumnHighlighter {
    struct Match { let column: NSRange; let values: [NSRange] }

    static func match(_ text: String, position: Int, allowValue: Bool, isCancelled: () -> Bool = { false }) -> Match? {
        guard !isCancelled() else { return nil }
        let units = Array(text.utf16), n = units.count
        guard position >= 0, position <= n, n > 0 else { return nil }
        var mask = units, i = 0, lo = 0, hi = n
        // Poll by distance rather than exact multiples: escapes can advance two units.
        var nextCheck = 4096
        func interrupted(_ index: Int) -> Bool {
            guard index >= nextCheck else { return false }
            nextCheck = index + 4096
            return isCancelled()
        }
        func isWhitespace(_ unit: UInt16) -> Bool {
            UnicodeScalar(unit).map { CharacterSet.whitespacesAndNewlines.contains($0) } ?? false
        }
        // Keep quoted spans opaque but nonblank so trimming comments preserves quoted tokens.
        func blank(_ a: Int, _ b: Int, comment: Bool = false) {
            for p in a..<b { mask[p] = comment ? 32 : 1 }
        }
        func hashStartsComment(_ index: Int) -> Bool {
            guard index + 1 < n, !isWhitespace(units[index + 1]) else { return true }
            if units[index + 1] == 62 { return false } // PostgreSQL #> and #>>
            var end = index
            while end > 0 && isWhitespace(mask[end - 1]) { end -= 1 }
            // SQL Server local and global temporary tables.
            if end > 0 && units[end - 1] == 35 { return false }
            return end < 4 || String(decoding: mask[(end - 4)..<end], as: UTF16.self).uppercased() != "INTO"
        }
        while i < n {
            if interrupted(i) { return nil }
            let c = units[i], next: UInt16 = i + 1 < n ? units[i + 1] : 0
            if c == 59 {
                if i >= position { hi = i; break }
                lo = i + 1
            }
            if (c == 45 && next == 45) || (c == 35 && hashStartsComment(i)) {
                let start = i
                while i < n && units[i] != 10 && units[i] != 13 { if interrupted(i) { return nil }; i += 1 }
                if (start..<i).contains(position) { return nil }
                blank(start, i, comment: true)
            } else if c == 47 && next == 42 {
                let start = i
                i += 2
                var depth = 1
                while i < n && depth > 0 {
                    if interrupted(i) { return nil }
                    if i + 1 < n && units[i] == 47 && units[i + 1] == 42 { depth += 1; i += 2 }
                    else if i + 1 < n && units[i] == 42 && units[i + 1] == 47 { depth -= 1; i += 2 }
                    else { i += 1 }
                }
                if (start..<i).contains(position) { return nil }
                blank(start, i, comment: true)
            } else if (c == 81 || c == 113) && next == 39 && i + 2 < n &&
                        (i == 0 || isWhitespace(units[i - 1]) || [40, 44].contains(units[i - 1])) {
                // Oracle alternative quoting, including paired delimiters.
                let start = i, delimiter = units[i + 2]
                let pairs: [UInt16: UInt16] = [40: 41, 60: 62, 91: 93, 123: 125]
                let end = pairs[delimiter] ?? delimiter
                i += 3
                while i + 1 < n && !(units[i] == end && units[i + 1] == 39) { if interrupted(i) { return nil }; i += 1 }
                i = min(n, i + 2)
                blank(start, i)
            } else if c == 36 {
                // PostgreSQL dollar-quoted text can contain commas, semicolons and quotes.
                // A tag is empty or starts with an ASCII letter/underscore, followed by word characters.
                func tagStart(_ x: UInt16) -> Bool { (65...90).contains(x) || (97...122).contains(x) || x == 95 }
                func tagPart(_ x: UInt16) -> Bool { tagStart(x) || (48...57).contains(x) }
                var tagEnd = i + 1
                if tagEnd < n && tagStart(units[tagEnd]) { tagEnd += 1; while tagEnd < n && tagPart(units[tagEnd]) { if interrupted(tagEnd) { return nil }; tagEnd += 1 } }
                if tagEnd < n && units[tagEnd] == 36 {
                    let delimiter = Array(units[i...tagEnd]), start = i
                    // Prefix table keeps long or repeated tags linear in document length.
                    var prefix = [Int](repeating: 0, count: delimiter.count), k = 0
                    for j in 1..<delimiter.count {
                        while k > 0 && delimiter[j] != delimiter[k] { k = prefix[k - 1] }
                        if delimiter[j] == delimiter[k] { k += 1 }; prefix[j] = k
                    }
                    i = tagEnd + 1
                    var matched = 0
                    while i < n {
                        if interrupted(i) { return nil }
                        while matched > 0 && units[i] != delimiter[matched] { matched = prefix[matched - 1] }
                        if units[i] == delimiter[matched] { matched += 1 }; i += 1
                        if matched == delimiter.count { break }
                    }
                    blank(start, i)
                } else { i += 1 }
            } else if c == 39 || c == 34 || c == 96 || c == 91 {
                let start = i, end: UInt16 = c == 91 ? 93 : c; i += 1
                while i < n {
                    if interrupted(i) { return nil }
                    if units[i] == 92 && c != 91 { i = min(n, i + 2); continue }
                    if units[i] == end { if i + 1 < n && units[i + 1] == end { i += 2; continue }; i += 1; break }; i += 1
                }; blank(start, i)
            } else { i += 1 }
        }
        guard lo <= hi, !isCancelled() else { return nil }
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
                while x < y && isWhitespace(mask[x]) { x += 1 }
                while y > x && isWhitespace(mask[y - 1]) { y -= 1 }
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
            while i < hi && isWhitespace(mask[i]) {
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
            while i < hi && isWhitespace(mask[i]) {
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
