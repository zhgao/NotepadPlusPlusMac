import Foundation

// INSERT column/value matching, inspired by zhgao/npp-sql-column-highlighter (MIT).
struct SQLColumnHighlighter {
    // Permit same-line T-SQL statements after a known command, but don't
    // search arbitrary prose or a nested expression for INSERT INTO.
    private static let commandHeads: Set<String> = [
        "ALTER", "BEGIN", "COMMIT", "CREATE", "DECLARE", "DELETE", "DROP",
        "ELSE", "END", "EXEC", "EXECUTE", "EXPLAIN", "IF", "INSERT", "MERGE", "PRINT",
        "RETURN", "ROLLBACK", "SELECT", "SET", "TRUNCATE", "UPDATE", "USE",
        "WHILE", "WITH"
    ]
    struct Match { let column: NSRange; let values: [NSRange] }

    static func match(_ text: String, position: Int, allowValue: Bool, isCancelled: () -> Bool = { false }) -> Match? {
        guard !isCancelled() else { return nil }
        let units = Array(text.utf16), n = units.count
        guard position >= 0, position <= n, n > 0 else { return nil }
        guard let (mask, lo, statementEnd) = SQLLexer.scan(units, position: position, isCancelled: isCancelled) else { return nil }
        var hi = statementEnd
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
        // Index only parentheses enclosing the caret. Descending through
        // nested WITH bodies then needs neither recursion nor repeated scans.
        var enclosingEnds = [Int: Int]()
        func bodyEnd(_ open: Int) -> Int? {
            if let end = enclosingEnds[open] { return end }
            if open >= position { return close(open) }
            var path = [open]
            for j in (open + 1)..<hi {
                if j % 4096 == 0 && isCancelled() { return nil }
                if mask[j] == 40 { path.append(j) }
                if mask[j] == 41 {
                    let begin = path.removeLast()
                    if begin < position && position < j { enclosingEnds[begin] = j }
                    if path.isEmpty { return j }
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
            // HIGH_PRIORITY is the longest recognized modifier.
            if i - begin > 13 { return "<identifier>" }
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

        // SQL Server permits adjacent statements without semicolons. Look
        // only up to the caret, ignoring masked text and nested expressions.
        // Keep WITH attached to its outer INSERT so the CTE grammar is checked.
        i = lo
        var command = token()
        var start = tokenStart
        var awaitingOuter = command == "WITH"
        var depth = 0, boundary = false
        var inScript = command.map(commandHeads.contains) ?? false
        var cursor = start
        while cursor < min(position, hi) {
            if interrupted(cursor) { return nil }
            let c = mask[cursor]
            if c == 40 { depth += 1 }
            if c == 41 && depth > 0 { depth -= 1 }
            if depth == 0 {
                // The lexer masks comments as spaces. Check both immediate
                // separation and the preceding significant unit to exclude
                // @insert, dbo. /* ... */ insert and unfinished operators.
                let insertCandidate = c == 73 || c == 105
                var inline = false
                if insertCandidate && !boundary && inScript && cursor > lo &&
                    SQLLexer.isWhitespace(mask[cursor - 1]) {
                    var prior = cursor - 1
                    while prior > lo && SQLLexer.isWhitespace(mask[prior]) {
                        if prior % 4096 == 0 && isCancelled() { return nil }
                        prior -= 1
                    }
                    inline = mask[prior] == 1 || wordUnit(mask[prior])
                }
                if inline || (boundary && (insertCandidate || c == 87 || c == 119 || awaitingOuter && wordUnit(c))) {
                    i = cursor
                    let candidate = token()
                    if candidate == "WITH" {
                        // A table hint starts WITH ( and belongs to its target.
                        if token() != "(" { start = cursor; awaitingOuter = true; inScript = true }
                    } else if candidate == "INSERT" {
                        if !awaitingOuter { start = cursor; inScript = true }
                        awaitingOuter = false
                    } else if candidate == "SELECT" || candidate == "UPDATE" || candidate == "DELETE" || candidate == "MERGE" {
                        awaitingOuter = false
                    }
                }
                if c == 41 || c == 10 || c == 13 { boundary = true }
                else if boundary && !SQLLexer.isWhitespace(c) { boundary = false }
            }
            cursor += 1
        }
        i = start
        nextCheck = start
        command = token()
        scopes: while command == "WITH" {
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
                guard part == "(", let last = bodyEnd(i - 1) else { return nil }
                if position >= i && position < last {
                    // Bound a data-modifying CTE to its own body. RETURNING,
                    // sibling definitions and the outer command are separate.
                    hi = last
                    command = token()
                    if command == "WITH" { continue scopes }
                    break
                }
                i = last + 1
                command = token()
                if command != "," { break }
                name = token()
            }
            guard command == "INSERT" else { return nil }
        }
        // Oracle multi-table inserts can repeat column names in every INTO.
        // Find the arm containing the caret, skipping entire expression lists.
        // A WHEN condition may itself contain a CASE ... WHEN ... THEN ... END.
        func multiTarget(_ modifier: String) -> String? {
            var part = modifier == "WHEN" ? modifier : token()
            let conditional = part == "WHEN"
            guard conditional || (modifier == "ALL" && part == "INTO") else { return nil }
            var fallback = false, sawTarget = false
            while let word = part, tokenStart <= position {
                switch word {
                case "WHEN":
                    guard conditional, !fallback else { return nil }
                    var cases = 0, hasCondition = false
                    condition: while true {
                        guard let term = token(), tokenStart <= position else { return nil }
                        switch term {
                        case "(":
                            guard let last = close(i - 1), last < position else { return nil }
                            i = last + 1
                        case "CASE": cases += 1
                        case "END":
                            guard cases > 0 else { return nil }
                            cases -= 1
                        case "THEN" where cases == 0:
                            guard hasCondition else { return nil }
                            break condition
                        case "INTO", "SELECT", "INSERT": return nil
                        default: break
                        }
                        hasCondition = true
                    }
                    guard token() == "INTO" else { return nil }
                    part = "INTO"
                    continue
                case "ELSE":
                    guard conditional, sawTarget, !fallback, token() == "INTO" else { return nil }
                    fallback = true
                    part = "INTO"
                    continue
                case "INTO":
                    sawTarget = true
                    let begin = i
                    part = nil
                    // Skip unrelated arms without allocating a String per token.
                    // Quoted text is opaque in mask, including embedded keywords.
                    while i < hi && i <= position {
                        if interrupted(i) { return nil }
                        if mask[i] == 40 {
                            guard let last = close(i) else { return nil }
                            if i < position && position < last {
                                i = begin
                                nextCheck = begin
                                return token()
                            }
                            i = last + 1
                            continue
                        }
                        guard wordUnit(mask[i]) else { i += 1; continue }
                        let first = i
                        repeat {
                            i += 1
                            if interrupted(i) { return nil }
                        } while i < hi && wordUnit(mask[i])
                        func matches(_ lowercase: StaticString) -> Bool {
                            guard i - first == lowercase.utf8CodeUnitCount else { return false }
                            for k in 0..<(i - first) {
                                if (mask[first + k] | 32) != UInt16(lowercase.utf8Start[k]) { return false }
                            }
                            return true
                        }
                        if matches("into") { part = "INTO" }
                        else if matches("when") { part = "WHEN" }
                        else if matches("else") { part = "ELSE" }
                        else if matches("select") || matches("insert") || matches("with") { return nil }
                        else { continue }
                        tokenStart = first
                        break
                    }
                    if i >= hi || part == nil { return nil }
                default: return nil
                }
            }
            return nil
        }
        var multi = false
        var target: String?
        if command == "INSERT" {
            let modifier = token()
            if let modifier, ["ALL", "FIRST", "WHEN"].contains(modifier) {
                multi = true
                target = multiTarget(modifier)
            } else if modifier == "TOP" {
                guard token() == "(", let last = close(i - 1),
                      mask[i..<last].contains(where: { !SQLLexer.isWhitespace($0) }) else { return nil }
                i = last + 1
                target = token()
                if target == "PERCENT" { target = token() }
                if target == "INTO" { target = token() }
            } else {
                var part = modifier
                var requiresInto = false
                while let word = part {
                    if word == "OR" {
                        guard let mode = token(), ["REPLACE", "IGNORE", "ABORT", "FAIL", "ROLLBACK"].contains(mode) else { return nil }
                        requiresInto = true
                    } else if !["IGNORE", "LOW_PRIORITY", "HIGH_PRIORITY", "DELAYED"].contains(word) {
                        break
                    }
                    part = token()
                }
                if requiresInto && part != "INTO" { return nil }
                target = part == "INTO" ? token() : part
            }
        }
        guard identifier(target) else { return nil }
        var part = token()
        while part == "." {
            part = token()
            if part == "." { continue } // database..table
            guard identifier(part) else { return nil }
            part = token()
        }
        if part == "PARTITION" || part == "SUBPARTITION" {
            guard token() == "(" else { return nil }
            repeat {
                guard identifier(token()) else { return nil }
                part = token()
            } while part == ","
            guard part == ")" else { return nil }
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
        var constructors: Bool?
        while i < hi {
            if interrupted(i) { return nil }
            while i < hi && SQLLexer.isWhitespace(mask[i]) {
                if interrupted(i) { return nil }
                i += 1
            }
            guard i < hi else { break }
            let usesRow = mask[i] != 40
            if let constructors, usesRow != constructors { break }
            constructors = usesRow
            if usesRow {
                guard !multi, token() == "ROW", token() == "(" else { break }
                i -= 1
            }
            guard let e = close(i) else { break }
            let row = split(i + 1, e)
            if row.count == columns.count && row.allSatisfy({ $0.length > 0 }) {
                if let column { hits.append(row[column]) }
                else if let index = row.firstIndex(where: { NSLocationInRange(position, $0) }) {
                    return Match(column: columns[index], values: [row[index]])
                }
            }
            if multi { break }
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
