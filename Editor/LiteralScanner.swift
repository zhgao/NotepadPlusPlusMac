import Foundation

extension SyntaxHighlighter {
    // Hide delimiters before matching ordinary words and numbers. The mask has
    // exactly the same UTF-16 length as the source, including surrogate pairs.
    static func maskedSource(_ text: String, language: SyntaxLanguage, tokens: inout [Token]) -> String {
        let units = Array(text.utf16), n = units.count
        if language == .sql {
            let result = SQLLexer.scan(units, emitBatch: { range in
                tokens.append(Token(range: range, kind: .keyword))
            }, emit: { range, comment in
                tokens.append(Token(range: range, kind: comment ? .comment : .string))
            })
            return String(decoding: result?.mask ?? units, as: UTF16.self)
        }
        var mask = units, i = 0
        func emit(_ start: Int, _ kind: Kind, literalStart: Int? = nil) {
            tokens.append(Token(range: NSRange(location: start, length: i - start), kind: kind, literalStart: literalStart))
            for j in start..<i { mask[j] = 32 }
        }
        func at(_ index: Int) -> UInt16 { index < n ? units[index] : 0 }
        func rawCPP(_ start: Int) -> Int? {
            guard at(start) == 82, at(start + 1) == 34 else { return nil }
            var open = start + 2
            while open < n && units[open] != 40 {
                guard open - start < 18, units[open] > 32, units[open] != 41, units[open] != 92 else { return nil }
                open += 1
            }
            guard open < n else { return nil }
            let delimiter = units[(start + 2)..<open]
            for close in (open + 1)..<n where units[close] == 41 {
                let end = close + 1 + delimiter.count
                if at(end) == 34 && units[(close + 1)..<end].elementsEqual(delimiter) { return end + 1 }
            }
            return n
        }
        // A suspended string remembers its exact delimiter while the ordinary
        // scanner handles expressions, including nested literals and comments.
        var interpolations: [(hashes: Int, size: Int, origin: Int, depth: Int)] = []
        func scanString(_ start: Int, quote: UInt16, hashes: Int, size: Int, origin: Int) {
            let triple = size == 3
            while i < n {
                if !triple && (units[i] == 10 || units[i] == 13) { break }
                if units[i] == 92 {
                    var escape = i + 1
                    while escape <= i + hashes && at(escape) == 35 { escape += 1 }
                    if escape == i + hashes + 1 {
                        if language == .swift && at(escape) == 40 {
                            // Keep both parentheses visible to folding and bracket matching.
                            interpolations.append((hashes, size, origin, 1))
                            i = escape
                            emit(start, .string, literalStart: origin)
                            i += 1
                            return
                        }
                        i = min(n, escape + (at(escape) == 13 && at(escape + 1) == 10 ? 2 : 1))
                        continue
                    }
                }
                if units[i] == quote && (!triple || (at(i + 1) == quote && at(i + 2) == quote)) {
                    var end = i + size
                    while end < i + size + hashes && at(end) == 35 { end += 1 }
                    if end == i + size + hashes { i = end; break }
                }
                i += 1
            }
            if i > start { emit(start, .string, literalStart: origin) }
        }
        while i < n {
            if !interpolations.isEmpty {
                let top = interpolations.count - 1
                if units[i] == 40 { interpolations[top].depth += 1 }
                if units[i] == 41 {
                    interpolations[top].depth -= 1
                    if interpolations[top].depth == 0 {
                        let outer = interpolations.removeLast()
                        i += 1
                        scanString(i, quote: 34, hashes: outer.hashes, size: outer.size, origin: outer.origin)
                        continue
                    }
                }
            }
            let start = i
            if at(i) == 47 && at(i + 1) == 47 {
                i += 2
                while i < n && units[i] != 13 && units[i] != 10 { i += 1 }
                emit(start, .comment)
                continue
            }
            if at(i) == 47 && at(i + 1) == 42 {
                i += 2
                var depth = 1
                while i < n && depth > 0 {
                    if language == .swift && at(i) == 47 && at(i + 1) == 42 { depth += 1; i += 2 }
                    else if at(i) == 42 && at(i + 1) == 47 { depth -= 1; i += 2 }
                    else { i += 1 }
                }
                emit(start, .comment)
                continue
            }
            // Do not mistake a numeric digit separator for a character literal.
            if language == .cpp && units[i] == 39 && i > 0 &&
                (48...57).contains(units[i - 1]) && (48...57).contains(at(i + 1)) {
                mask[i] = 48 // Keep the literal contiguous for numeric matching.
                i += 1
                continue
            }
            if language == .cpp, let end = rawCPP(i) {
                i = end
                emit(start, .string)
                continue
            }
            if language == .swift { while at(i) == 35 { i += 1 } }
            let hashes = i - start, quote = at(i)
            guard quote == 34 || (quote == 39 && language == .cpp) else {
                if hashes == 0 { i += 1 }
                continue
            }
            let triple = language == .swift && at(i + 1) == 34 && at(i + 2) == 34
            let size = triple ? 3 : 1
            i += size
            scanString(start, quote: quote, hashes: hashes, size: size, origin: start)
        }
        return String(decoding: mask, as: UTF16.self)
    }
}
