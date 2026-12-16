import Foundation

// INSERT column/value matching, inspired by zhgao/npp-sql-column-highlighter (MIT).
struct SQLColumnHighlighter {
    private static let explicitInsert = try! NSRegularExpression(
        pattern: #"(?<![\w@.$#])INSERT(?:\s+OR\s+(?:REPLACE|IGNORE|ABORT|FAIL|ROLLBACK)|\s+(?:LOW_PRIORITY|DELAYED|HIGH_PRIORITY|IGNORE))*\s+INTO\b"#,
        options: [.caseInsensitive])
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
        // Keep quoted identifiers opaque and consume @variables as one token.
        // The lexer already replaced comments with whitespace and quotes with 1s.
        func wordUnit(_ u: UInt16) -> Bool {
            (65...90).contains(u) || (97...122).contains(u) || (48...57).contains(u) ||
                u == 95 || u == 64 || u == 35 || u == 36 || (u >= 128 && !SQLLexer.isWhitespace(u))
        }
        var tokenStart = lo
        func token() -> String? {
            while i < hi && SQLLexer.isWhitespace(mask[i]) {
                if interrupted(i) { return nil }
                i += 1
            }
            guard i < hi, !interrupted(i) else { return nil }
            let begin = i
            tokenStart = i
            if wordUnit(mask[i]) {
                repeat {
                    i += 1
                    if interrupted(i) { return nil }
                } while i < hi && wordUnit(mask[i])
            } else if mask[i] == 1 {
                repeat {
                    i += 1
                    if interrupted(i) { return nil }
                } while i < hi && mask[i] == 1
                return "<quoted>"
            } else { i += 1 }
            if i - begin > 12 { return "<identifier>" }
            return String(decoding: mask[begin..<i], as: UTF16.self).uppercased()
        }

        func identifier(_ word: String?) -> Bool {
            guard let word else { return false }
            if word == "<quoted>" { return units[tokenStart] != 39 }
            switch word {
            case "INTO", "SELECT", "VALUES", "EXEC", "EXECUTE", "INSERT", "WITH", "PERCENT", "@", "#", "##": return false
            default: return wordUnit(mask[tokenStart]) && !(48...57).contains(mask[tokenStart])
            }
        }

        // Skip complete CTE definitions, including optional column lists and
        // nested calls. Only the outer command may supply the INSERT target.
        i = lo
        var command = token()
        let hasCTE = command == "WITH"
        if hasCTE {
            var name = token()
            if name == "RECURSIVE" { name = token() }
            while true {
                guard identifier(name) else { return nil }
                var part = token()
                if part == "(" {
                    guard let last = close(i - 1) else { return nil }
                    i = last + 1
                    part = token()
                }
                guard part == "AS" else { return nil }
                part = token()
                if part == "NOT" {
                    guard token() == "MATERIALIZED" else { return nil }
                    part = token()
                } else if part == "MATERIALIZED" { part = token() }
                guard part == "(", let last = close(i - 1) else { return nil }
                i = last + 1
                command = token()
                if command != "," { break }
                name = token()
            }
            guard command == "INSERT" else { return nil }
        }
        let commandStart = tokenStart
        var target: String?
        if command == "INSERT" {
            let modifier = token()
            if modifier == "TOP" {
                guard token() == "(", let last = close(i - 1),
                      mask[i..<last].contains(where: { !SQLLexer.isWhitespace($0) }) else { return nil }
                i = last + 1
                target = token()
                if target == "PERCENT" { target = token() }
                if target == "INTO" { target = token() }
            } else if modifier == "INTO" {
                target = token()
            } else if let modifier, !["OR", "IGNORE", "LOW_PRIORITY", "HIGH_PRIORITY", "DELAYED"].contains(modifier) {
                target = modifier
            }
        }
        if target == nil {
            let start = hasCTE ? commandStart : lo
            let masked = String(decoding: mask[start..<hi], as: UTF16.self)
            let whole = NSRange(location: 0, length: hi - start)
            guard let ins = explicitInsert.firstMatch(in: masked, range: whole) else { return nil }
            i = start + NSMaxRange(ins.range)
            target = token()
        }
        guard identifier(target) else { return nil }
        var part = token()
        while part == "." {
            part = token()
            if part == "." { continue } // database..table
            guard identifier(part) else { return nil }
            part = token()
        }
        if part == "AS" {
            guard identifier(token()) else { return nil }
            part = token()
        }
        if part == "WITH" {
            guard token() == "(" else { return nil }
            guard let hintEnd = close(i - 1) else { return nil }
            i = hintEnd + 1
            part = token()
        }
        guard part == "(" else { return nil }
        guard let end = close(i - 1) else { return nil }
        let columns = split(i, end)
        guard !columns.isEmpty, columns.allSatisfy({ $0.length > 0 }) else { return nil }
        i = end + 1
        switch token() {
        case "VALUES", "VALUE": break
        case "OVERRIDING":
            guard let mode = token(), mode == "SYSTEM" || mode == "USER",
                  token() == "VALUE", let rows = token(), rows == "VALUE" || rows == "VALUES" else { return nil }
        case "OUTPUT":
            // Only a top-level VALUES starts the source rows. Skip complete
            // function calls and output destination lists, including nested commas.
            var hasExpression = false
            var writingOutput = false
            var returningOutput = false
            while true {
                guard let part = token() else { return nil }
                if part == "VALUES" {
                    guard hasExpression else { return nil }
                    break
                }
                switch part {
                case "SELECT", "EXEC", "EXECUTE", "DEFAULT", "INSERT", "UPDATE", "DELETE", "MERGE", "GO", ")":
                    return nil
                case "(":
                    guard let last = close(i - 1) else { return nil }
                    i = last + 1
                    hasExpression = true
                case "INTO":
                    guard hasExpression, !writingOutput else { return nil }
                    writingOutput = true
                    hasExpression = false
                case "OUTPUT":
                    guard writingOutput, hasExpression, !returningOutput else { return nil }
                    returningOutput = true
                    hasExpression = false
                case ",":
                    guard hasExpression, !writingOutput || returningOutput else { return nil }
                    hasExpression = false
                default: hasExpression = true
                }
            }
        default: return nil
        }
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
