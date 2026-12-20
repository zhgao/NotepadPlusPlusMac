import Foundation

extension SyntaxHighlighter {
    // Hide delimiters before matching ordinary words and numbers. The mask has
    // exactly the same UTF-16 length as the source, including surrogate pairs.
    static func maskedSource(_ text: String, language: SyntaxLanguage, tokens: inout [Token], cancellation: SearchCancellation? = nil) -> String {
        let units = Array(text.utf16), n = units.count
        if language == .python { return maskedPython(units, tokens: &tokens) }
        if language == .sql {
            let result = SQLLexer.scan(units, isCancelled: { cancellation?.isCancelled == true }, emitBatch: { range in
                tokens.append(Token(range: range, kind: .keyword))
            }, delimiter: { range, origin in
                tokens.append(Token(range: range, kind: .string, literalStart: origin))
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
        var swiftRegex = SwiftRegexScanner(units)
        let js = language == .javascript
        let open: UInt16 = js ? 123 : 40, close: UInt16 = js ? 125 : 41
        var slash = JavaScriptSlashContext()
        func lineBreak(_ c: UInt16) -> Bool {
            c == 10 || c == 13 || (js && (c == 0x2028 || c == 0x2029))
        }
        // A slash in a character class or after a backslash is part of the pattern.
        func regexEnd(_ start: Int) -> Int? {
            var j = start + 1, inClass = false
            while j < n && !lineBreak(units[j]) {
                switch units[j] {
                case 92:
                    guard !lineBreak(at(j + 1)) else { return nil }
                    j += 1
                case 91: inClass = true
                case 93: inClass = false
                case 47 where !inClass:
                    j += 1
                    while (97...122).contains(at(j)) { j += 1 }
                    return j
                default: break
                }
                j += 1
            }
            return nil
        }
        // A suspended string remembers its exact delimiter while the ordinary
        // scanner handles expressions, including nested literals and comments.
        var interpolations: [(hashes: Int, size: Int, origin: Int, depth: Int)] = []
        func scanString(_ start: Int, quote: UInt16, hashes: Int, size: Int, origin: Int) {
            let triple = size == 3
            while i < n {
                if !triple && quote != 96 && lineBreak(units[i]) { break }
                if js && quote == 96 && units[i] == 36 && at(i + 1) == open {
                    interpolations.append((0, 1, origin, 1))
                    i += 1
                    emit(start, .string, literalStart: origin)
                    i += 1
                    slash.beginInterpolation()
                    return
                }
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
            if js { slash.position = .value }
            if i > start { emit(start, .string, literalStart: origin) }
        }
        while i < n {
            if !interpolations.isEmpty {
                let top = interpolations.count - 1
                if units[i] == open { interpolations[top].depth += 1 }
                if units[i] == close {
                    interpolations[top].depth -= 1
                    if interpolations[top].depth == 0 {
                        let outer = interpolations.removeLast()
                        if js { slash.endInterpolation() }
                        i += 1
                        scanString(i, quote: js ? 96 : 34, hashes: outer.hashes, size: outer.size, origin: outer.origin)
                        continue
                    }
                }
            }
            let start = i
            if at(i) == 47 && at(i + 1) == 47 {
                i += 2
                while i < n && !lineBreak(units[i]) { i += 1 }
                emit(start, .comment)
                continue
            }
            if at(i) == 47 && at(i + 1) == 42 {
                i += 2
                var depth = 1
                while i < n && depth > 0 {
                    if language == .swift && at(i) == 47 && at(i + 1) == 42 { depth += 1; i += 2 }
                    else if at(i) == 42 && at(i + 1) == 47 { depth -= 1; i += 2 }
                    else {
                        if js && lineBreak(units[i]) { slash.newline() }
                        i += 1
                    }
                }
                emit(start, .comment)
                continue
            }
            if js {
                let c = units[i]
                if c == 47 && slash.canStartRegex, let end = regexEnd(i) {
                    i = end
                    emit(start, .string)
                    slash.position = .value
                    continue
                }
                if c == 96 || c == 34 || c == 39 {
                    i += 1
                    scanString(start, quote: c, hashes: 0, size: 1, origin: start)
                    continue
                }
                // Whitespace and comments do not consume a pending control header.
                if JavaScriptSlashContext.isSpace(c) {
                    if lineBreak(c) { slash.newline() }
                    i += 1
                    continue
                }
                if JavaScriptSlashContext.isIdentifierUnit(c) {
                    repeat { i += 1 } while JavaScriptSlashContext.isIdentifierUnit(at(i))
                    slash.word(String(decoding: units[start..<i], as: UTF16.self))
                    continue
                }
                if (c == 43 || c == 45) && at(i + 1) == c {
                    slash.position = slash.canStartRegex ? .expression : .value
                    i += 2
                    continue
                }
                if c == 46 && at(i + 1) == 46 && at(i + 2) == 46 {
                    slash.position = .expression
                    i += 3
                    continue
                }
                if c == 61 && at(i + 1) == 62 {
                    slash.position = .arrow
                    i += 2
                    continue
                }
                slash.punctuation(c)
                i += 1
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
            if language == .swift, quote == 47,
               let end = swiftRegex.end(slash: i, hashes: hashes, tokens: tokens) {
                i = end
                emit(start, .string)
                continue
            }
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

// A control header introduces a statement. A call with identical punctuation
// produces a value. Keep that distinction across nested calls and comments.
private struct JavaScriptSlashContext {
    enum Position {
        case statement, expression, value, member, control, forHeader, arrow
        case classDeclaration, classExpression, afterCall, lineAfterValue
        case jump, endStatement, returnKeyword
        case functionDeclaration, functionExpression, declarationBody, expressionBody, asyncDeclaration
    }
    var position = Position.statement
    private var parentheses = [Position]()
    private var braces = [Position]()
    private var squares = 0
    private var templateDepth = 0
    private var depth: Int { parentheses.count + braces.count + squares + templateDepth }
    // Only a brace back at the heritage expression's original depth opens
    // the class body. Mixins can take objects, callbacks or other classes.
    private var heritage = [(depth: Int, after: Position)]()

    var canStartRegex: Bool {
        switch position {
        case .value, .member, .asyncDeclaration, .afterCall, .lineAfterValue, .jump, .endStatement: return false
        default: return true
        }
    }

    mutating func beginInterpolation() {
        templateDepth += 1
        position = .expression
    }
    mutating func endInterpolation() {
        templateDepth -= 1
        discardNestedHeaders()
    }
    private mutating func discardNestedHeaders() {
        while let last = heritage.last, last.depth > depth { heritage.removeLast() }
    }

    mutating func newline() {
        switch position {
        case .jump, .endStatement, .returnKeyword: position = .statement
        // A slash can continue a division across a newline. A declaration
        // keyword here, however, starts a new statement.
        case .value, .afterCall, .asyncDeclaration: position = .lineAfterValue
        default: break
        }
    }

    static func isSpace(_ c: UInt16) -> Bool {
        switch c {
        case 0...32, 0xA0, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF: return true
        default: return false
        }
    }

    static func isIdentifierUnit(_ c: UInt16) -> Bool {
        (97...122).contains(c | 32) || (48...57).contains(c) ||
            c == 95 || c == 36 || (c >= 128 && !isSpace(c))
    }

    mutating func word(_ word: String) {
        if position == .member { position = .value; return }
        if position == .functionDeclaration || position == .functionExpression { return }
        if position == .jump { position = .endStatement; return }
        if position == .classDeclaration || position == .classExpression {
            if word == "extends" {
                heritage.append((depth, position == .classDeclaration ? .statement : .value))
                position = .expression
            }
            return
        }
        if position == .lineAfterValue { position = word == "of" ? .value : .statement }
        if position == .forHeader && word == "await" { return }
        switch word {
        case "if", "while", "switch", "catch", "with": position = .control
        case "for": position = .forHeader
        case "export" where position == .statement, "default" where position == .statement:
            position = .statement
        case "async" where position == .statement: position = .asyncDeclaration
        case "class": position = position == .statement ? .classDeclaration : .classExpression
        case "break", "continue": position = .jump
        case "debugger": position = .endStatement
        case "return": position = .returnKeyword
        case "function":
            position = position == .statement || position == .asyncDeclaration ? .functionDeclaration : .functionExpression
        case "else", "do", "try", "finally": position = .statement
        case "throw", "case", "yield", "await", "typeof", "void",
             "delete", "in", "instanceof", "new": position = .expression
        case "of" where parentheses.last == .forHeader && position == .value: position = .expression
        default: position = .value
        }
    }

    mutating func punctuation(_ c: UInt16) {
        switch c {
        case 40: // (
            switch position {
            case .control, .forHeader, .functionDeclaration, .functionExpression: parentheses.append(position)
            default: parentheses.append(.value)
            }
            position = .expression
        case 41: // )
            switch parentheses.popLast() {
            case .control, .forHeader: position = .statement
            case .functionDeclaration: position = .declarationBody
            case .functionExpression: position = .expressionBody
            default: position = .afterCall
            }
            discardNestedHeaders()
        case 123: // { ... } can close a statement block or produce a value.
            if position == .classDeclaration || position == .classExpression {
                braces.append(position == .classDeclaration ? .statement : .value)
                position = .statement
                return
            }
            if heritage.last?.depth == depth {
                braces.append(heritage.removeLast().after)
                position = .statement
                return
            }
            let block = position == .statement || position == .declarationBody || position == .control
            braces.append(block ? .statement : .value)
            position = block || position == .arrow || position == .expressionBody || position == .afterCall ? .statement : .expression
        case 125:
            position = braces.popLast() ?? .value
            discardNestedHeaders()
        case 59:
            while heritage.last?.depth == depth { heritage.removeLast() }
            position = .statement
        case 91:
            squares += 1
            position = .expression
        case 93:
            squares = max(0, squares - 1)
            discardNestedHeaders()
            position = .value
        case 46: position = .member
        case 42 where position == .functionDeclaration || position == .functionExpression: break
        default: position = .expression
        }
    }
}
