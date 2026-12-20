import Foundation

// A nil position scans the complete document. A caret limits work to its
// statement and rejects clicks inside comments. All offsets stay in UTF-16.
enum SQLLexer {
    static func isWhitespace(_ unit: UInt16) -> Bool {
        UnicodeScalar(unit).map { CharacterSet.whitespacesAndNewlines.contains($0) } ?? false
    }

    private struct DollarQuote {
        let statement: Int
        let start: Int
        let end: Int
        let width: Int
        var body: Range<Int> { (start + width)..<(end - width) }
    }

    static func scan(_ units: [UInt16], position: Int? = nil,
                     isCancelled: () -> Bool = { false },
                     emitBatch: (NSRange) -> Void = { _ in },
                     delimiter: (NSRange, Int) -> Void = { _, _ in },
                     emit: (NSRange, Bool) -> Void = { _, _ in }) -> (mask: [UInt16], lo: Int, hi: Int)? {
        var quotes = [DollarQuote]()
        guard var result = scanRaw(units, position: position, isCancelled: isCancelled,
            dollar: { quote in
                if let position, !quote.body.contains(position) { return }
                quotes.append(quote)
            }, emitBatch: emitBatch, emit: emit) else { return nil }
        // Resolve LANGUAGE after masking the whole statement. A string in a
        // default argument, comment or ordinary VALUES row cannot opt into SQL.
        var statement = -1, bodyStart: Int?
        for quote in quotes {
            if isCancelled() { return nil }
            if quote.statement != statement {
                statement = quote.statement
                bodyStart = routineBody(in: result.mask, source: units, from: statement, through: result.hi, isCancelled: isCancelled)
            }
            guard bodyStart == quote.start else {
                emit(NSRange(location: quote.start, length: quote.end - quote.start), false)
                continue
            }
            let base = quote.body.lowerBound
            let local = position.map { $0 - base }
            delimiter(NSRange(location: quote.start, length: quote.width), quote.start)
            guard let inner = scanRaw(Array(units[quote.body]), position: local, isCancelled: isCancelled,
                dollar: nil, emit: { range, comment in
                    emit(NSRange(location: range.location + base, length: range.length), comment)
                }) else { return nil }
            result.mask.replaceSubrange(quote.body, with: inner.mask)
            delimiter(NSRange(location: quote.body.upperBound, length: quote.width), quote.start)
            if position != nil { return (result.mask, base + inner.lo, base + inner.hi) }
        }
        return isCancelled() ? nil : result
    }

    private static func routineBody(in mask: [UInt16], source: [UInt16], from start: Int, through end: Int,
                                    isCancelled: () -> Bool) -> Int? {
        var i = start, depth = 0
        func skip() {
            while i < end && isWhitespace(mask[i]) { i += 1 }
        }
        func word() -> String {
            skip()
            let a = i
            while i < end {
                let c = mask[i]
                guard (97...122).contains(c | 32) || (48...57).contains(c) || c == 95 || c == 36 else { break }
                i += 1
            }
            return i - a > 16 ? "?" : String(decoding: mask[a..<i], as: UTF16.self).uppercased()
        }
        let command = word()
        if command == "CREATE" {
            var kind = word()
            if kind == "OR" {
                guard word() == "REPLACE" else { return nil }
                kind = word()
            }
            guard kind == "FUNCTION" || kind == "PROCEDURE" else { return nil }
        } else if command != "DO" { return nil }
        var language: String?, body: Int?
        while i < end {
            if i % 4096 == 0 && isCancelled() { return nil }
            let c = mask[i]
            if c == 59 { break }
            if c == 40 { depth += 1 }
            if c == 41 { depth = max(0, depth - 1) }
            if depth != 0 || isWhitespace(c) { i += 1; continue }
            if let body, let language { return ["SQL", "PLPGSQL"].contains(language) ? body : nil }
            if command == "DO" && c == 1 && body == nil { body = i }
            if c == 1 { i += 1; continue }
            let token = word()
            if token == "LANGUAGE" {
                skip()
                if i < end && (source[i] == 34 || source[i] == 39) {
                    let a = i
                    i += 1
                    while i < end && mask[i] == 1 && i - a <= 10 { i += 1 }
                    guard i > a + 1, source[i - 1] == source[a] else { return nil }
                    language = String(decoding: source[(a + 1)..<(i - 1)], as: UTF16.self).uppercased()
                } else { language = word() }
            } else if token == "AS" && command == "CREATE" {
                skip()
                if i < end && mask[i] == 1 { body = i }
            } else if token.isEmpty { i += 1 }
        }
        guard language == "PLPGSQL" || language == "SQL" || (language == nil && command == "DO") else { return nil }
        return body
    }

    private static func scanRaw(_ units: [UInt16], position: Int?,
                     isCancelled: () -> Bool, dollar: ((DollarQuote) -> Void)?,
                     emitBatch: (NSRange) -> Void = { _ in },
                     emit: (NSRange, Bool) -> Void = { _, _ in }) -> (mask: [UInt16], lo: Int, hi: Int)? {
        let n = units.count
        var mask = units, i = 0, lo = 0, hi = n
        // Poll by distance rather than exact multiples: escapes can advance two units.
        var nextCheck = 4096
        func interrupted(_ index: Int) -> Bool {
            guard index >= nextCheck else { return false }
            nextCheck = index + 4096
            return isCancelled()
        }
        // Delay recognition until the whole line is masked. A GO command can
        // have a positive repeat count and comments, but no SQL on that line.
        var statement = 0
        var candidate: Int?
        func finishLine(_ end: Int) {
            guard dollar != nil, let start = candidate else { return }
            candidate = nil
            var before = start
            while before > 0 && units[before - 1] != 10 && units[before - 1] != 13 {
                guard isWhitespace(mask[before - 1]) else { return }
                before -= 1
            }
            var p = start + 2
            while p < end && isWhitespace(mask[p]) { p += 1 }
            if p < end {
                guard p > start + 2 else { return }
                var positive = false
                while p < end && (48...57).contains(mask[p]) {
                    if mask[p] != 48 { positive = true }
                    p += 1
                }
                guard positive else { return }
                while p < end && isWhitespace(mask[p]) { p += 1 }
                guard p == end else { return }
            }
            statement = end
            emitBatch(NSRange(location: start, length: 2))
            if let position {
                if position < end { hi = start }
                else { lo = end }
            }
        }
        // Keep quoted spans opaque but nonblank so trimming comments preserves quoted tokens.
        func blank(_ a: Int, _ b: Int, comment: Bool = false, deferred: Bool = false) {
            if !deferred { emit(NSRange(location: a, length: b - a), comment) }
            for p in a..<b {
                if candidate != nil && (units[p] == 10 || units[p] == 13) { finishLine(p) }
                mask[p] = comment ? 32 : 1
            }
        }
        var previousHash: (index: Int, end: Int)?
        func hashStartsComment(_ index: Int) -> Bool {
            guard index + 1 < n, !SQLLexer.isWhitespace(units[index + 1]) else { return true }
            if units[index + 1] == 62 { return false } // PostgreSQL #> and #>>
            var end = index
            while end > 0 && isWhitespace(mask[end - 1]) {
                end -= 1
                if let previousHash, end == previousHash.index { end = previousHash.end; break }
            }
            previousHash = (index, end)
            // SQL Server local and global temporary tables.
            if end > 0 && units[end - 1] == 35 { return false }
            var start = end
            while start > 0 && end - start < 7 && ((65...90).contains(mask[start - 1]) || (97...122).contains(mask[start - 1])) { start -= 1 }
            let previous = String(decoding: mask[start..<end], as: UTF16.self).uppercased()
            if previous == "INSERT" { return false }
            // A temporary table can directly follow INSERT TOP (...) [PERCENT].
            // Only inspect this prefix for a hash following a closing parenthesis.
            var cursor = previous == "PERCENT" ? start : end
            while cursor > 0 && isWhitespace(mask[cursor - 1]) { cursor -= 1 }
            if cursor > 0 && mask[cursor - 1] == 41 {
                var depth = 0
                repeat {
                    cursor -= 1
                    if mask[cursor] == 41 { depth += 1 }
                    if mask[cursor] == 40 { depth -= 1 }
                } while cursor > 0 && depth > 0
                func precedingWord() -> String {
                    while cursor > 0 && isWhitespace(mask[cursor - 1]) { cursor -= 1 }
                    let end = cursor
                    while cursor > 0 && end - cursor < 7 && ((65...90).contains(mask[cursor - 1]) || (97...122).contains(mask[cursor - 1])) { cursor -= 1 }
                    return String(decoding: mask[cursor..<end], as: UTF16.self).uppercased()
                }
                if depth == 0 && precedingWord() == "TOP" && precedingWord() == "INSERT" { return false }
            }
            return !["INTO", "FROM", "JOIN", "TABLE", "UPDATE"].contains(previous)
        }
        while i < hi {
            if interrupted(i) { return nil }
            let c = units[i], next: UInt16 = i + 1 < n ? units[i + 1] : 0
            if c == 10 || c == 13 {
                finishLine(i)
                if i >= hi { break }
            } else if (c == 71 || c == 103) && (next == 79 || next == 111) {
                candidate = i
            } else if c == 59 {
                statement = i + 1
                candidate = nil
            }
            if c == 59, let position {
                if i >= position { hi = i; break }
                lo = i + 1
            }
            if (c == 45 && next == 45) || (c == 35 && hashStartsComment(i)) {
                let start = i
                while i < n && units[i] != 10 && units[i] != 13 { if interrupted(i) { return nil }; i += 1 }
                if let position, (start..<i).contains(position) { return nil }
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
                if let position, (start..<i).contains(position) { return nil }
                blank(start, i, comment: true)
            } else if (c == 81 || c == 113) && next == 39 && i + 2 < n &&
                        (i == 0 || SQLLexer.isWhitespace(units[i - 1]) || [40, 44].contains(units[i - 1])) {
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
                    let deferred = matched == delimiter.count && dollar != nil
                    if deferred { dollar?(DollarQuote(statement: statement, start: start, end: i, width: delimiter.count)) }
                    blank(start, i, deferred: deferred)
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
        if i == n { finishLine(n) }
        guard lo <= hi, !isCancelled() else { return nil }
        return (mask, lo, hi)
    }
}
