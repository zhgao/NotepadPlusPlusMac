import Foundation

// INSERT column/value matching, inspired by zhgao/npp-sql-column-highlighter (MIT).
struct SQLColumnHighlighter {
    struct Match { let column: NSRange; let values: [NSRange] }

    static func match(_ text: String, position: Int, allowValue: Bool) -> Match? {
        let units = Array(text.utf16), n = units.count
        guard position >= 0, position <= n, n > 0 else { return nil }
        var mask = units, i = 0
        func blank(_ a: Int, _ b: Int) { if a < b { for p in a..<b { mask[p] = 32 } } }
        while i < n {
            let c = units[i], next: UInt16 = i + 1 < n ? units[i + 1] : 0
            if (c == 45 && next == 45) || c == 35 {
                let start = i; while i < n && units[i] != 10 && units[i] != 13 { i += 1 }; blank(start, i)
            } else if c == 47 && next == 42 {
                let start = i; i += 2; while i + 1 < n && !(units[i] == 42 && units[i + 1] == 47) { i += 1 }; i = min(n, i + 2); blank(start, i)
            } else if c == 36 {
                // PostgreSQL dollar-quoted text can contain commas, semicolons and quotes.
                // A tag is empty or starts with an ASCII letter/underscore, followed by word characters.
                func tagStart(_ x: UInt16) -> Bool { (65...90).contains(x) || (97...122).contains(x) || x == 95 }
                func tagPart(_ x: UInt16) -> Bool { tagStart(x) || (48...57).contains(x) }
                var tagEnd = i + 1
                if tagEnd < n && tagStart(units[tagEnd]) { tagEnd += 1; while tagEnd < n && tagPart(units[tagEnd]) { tagEnd += 1 } }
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
                        while matched > 0 && units[i] != delimiter[matched] { matched = prefix[matched - 1] }
                        if units[i] == delimiter[matched] { matched += 1 }; i += 1
                        if matched == delimiter.count { break }
                    }
                    blank(start, i)
                } else { i += 1 }
            } else if c == 39 || c == 34 || c == 96 || c == 91 {
                let start = i, end: UInt16 = c == 91 ? 93 : c; i += 1
                while i < n {
                    if units[i] == 92 && c != 91 { i = min(n, i + 2); continue }
                    if units[i] == end { if i + 1 < n && units[i + 1] == end { i += 2; continue }; i += 1; break }; i += 1
                }; blank(start, i)
            } else { i += 1 }
        }
        var lo = 0, hi = n
        for p in 0..<n where mask[p] == 59 { if p < position { lo = p + 1 } else { hi = p; break } }
        guard lo <= hi else { return nil }
        let masked = String(decoding: mask[lo..<hi], as: UTF16.self) as NSString
        let whole = NSRange(location: 0, length: masked.length)
        guard let insert = try? NSRegularExpression(pattern: "\\bINSERT\\s+INTO\\b", options: [.caseInsensitive]), let ins = insert.firstMatch(in: masked as String, range: whole) else { return nil }
        let start = lo + NSMaxRange(ins.range)
        guard let open = (start..<hi).first(where: { mask[$0] == 40 }) else { return nil }
        func close(_ open: Int) -> Int? { var depth = 0; for j in open..<hi { if mask[j] == 40 { depth += 1 }; if mask[j] == 41 { depth -= 1; if depth == 0 { return j } } }; return nil }
        func split(_ a: Int, _ b: Int) -> [NSRange] {
            var out: [NSRange] = [], start = a, depth = 0
            func isWhitespace(_ unit: UInt16) -> Bool { UnicodeScalar(unit).map { CharacterSet.whitespacesAndNewlines.contains($0) } ?? false }
            func add(_ end: Int) { var x = start, y = end; while x < y && isWhitespace(units[x]) { x += 1 }; while y > x && isWhitespace(units[y-1]) { y -= 1 }; out.append(NSRange(location: x, length: y-x)) }
            if a < b { for j in a..<b { if mask[j] == 40 { depth += 1 }; if mask[j] == 41 { depth -= 1 }; if mask[j] == 44 && depth == 0 { add(j); start = j + 1 } } }; add(b); return out
        }
        guard let end = close(open) else { return nil }
        let columns = split(open + 1, end)
        let afterColumns = end + 1 - lo
        let search = NSRange(location: afterColumns, length: masked.length - afterColumns)
        guard let regex = try? NSRegularExpression(pattern: "\\bVALUES\\b", options: [.caseInsensitive]), let values = regex.firstMatch(in: masked as String, range: search) else { return nil }
        i = lo + NSMaxRange(values.range); var rows: [[NSRange]] = []
        while i < hi {
            if mask[i] == 32 || mask[i] == 9 || mask[i] == 10 || mask[i] == 13 || mask[i] == 44 { i += 1; continue }
            guard mask[i] == 40, let e = close(i) else { break }; rows.append(split(i + 1, e)); i = e + 1
        }
        guard !rows.isEmpty else { return nil }
        func contains(_ r: NSRange) -> Bool { r.length > 0 && position >= r.location && position < NSMaxRange(r) }
        for (idx, col) in columns.enumerated() where contains(col) { return Match(column: col, values: rows.compactMap { idx < $0.count ? $0[idx] : nil }) }
        if allowValue { for row in rows { for (idx, value) in row.enumerated() where idx < columns.count && contains(value) { return Match(column: columns[idx], values: [value]) } } }
        return nil
    }
}
