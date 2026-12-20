import Foundation

extension SyntaxHighlighter {
    // Each field suspends its enclosing string or format specifier. Keeping
    // these frames on a stack also handles deeply nested, incomplete input.
    private struct PythonString {
        let origin: Int
        let quote: UInt16
        let width: Int
        let interpolated: Bool
        let raw: Bool
    }

    static func maskedPython(_ units: [UInt16], tokens: inout [Token]) -> String {
        enum Frame {
            case literal(PythonString)
            case field(PythonString, Int)
            case format(PythonString)
        }
        var frames = [Frame]()
        var mask = units, i = 0
        let n = units.count
        func at(_ j: Int) -> UInt16 { j < n ? units[j] : 0 }
        func quote(_ c: UInt16) -> Bool { c == 34 || c == 39 }
        func newline(_ c: UInt16) -> Bool { c == 10 || c == 13 }
        func emit(_ start: Int, _ kind: Kind, origin: Int? = nil) {
            guard i > start else { return }
            tokens.append(Token(range: NSRange(location: start, length: i - start), kind: kind, literalStart: origin))
            for j in start..<i { mask[j] = 32 }
        }
        func stringStart() -> PythonString? {
            var j = i, raw = false, interpolated = false
            if !quote(at(j)) {
                let first = at(j) | 32
                guard first == 102 || first == 116 || first == 114 || first == 98 || first == 117 else { return nil }
                if i > 0 {
                    let previous = at(i - 1)
                    if (97...122).contains(previous | 32) || (48...57).contains(previous) ||
                        previous == 95 || previous >= 128 { return nil }
                }
                j += 1
                if !quote(at(j)) { j += 1 }
                guard quote(at(j)) else { return nil }
                let prefix = String(decoding: units[i..<j], as: UTF16.self).lowercased()
                switch prefix {
                case "f", "t", "fr", "rf", "tr", "rt": interpolated = true
                case "b", "r", "br", "rb", "u": break
                default: return nil
                }
                raw = prefix.contains("r")
            }
            let q = at(j)
            let width = at(j + 1) == q && at(j + 2) == q ? 3 : 1
            let literal = PythonString(origin: i, quote: q, width: width, interpolated: interpolated, raw: raw)
            i = j + width
            return literal
        }

        var segment = 0
        while i < n {
            let c = units[i]
            switch frames.last {
            case .literal(let s):
                if c == s.quote && (s.width == 1 || (at(i + 1) == c && at(i + 2) == c)) {
                    i += s.width
                    emit(segment, .string, origin: s.origin)
                    frames.removeLast()
                } else if s.width == 1 && newline(c) {
                    emit(segment, .string, origin: s.origin)
                    frames.removeLast()
                } else if s.interpolated && (c == 123 || c == 125) && at(i + 1) == c {
                    i += 2
                } else if s.interpolated && c == 123 {
                    emit(segment, .string, origin: s.origin)
                    frames.append(.field(s, 0))
                    i += 1
                } else if c == 92 {
                    let next = at(i + 1)
                    if !s.raw && next == 78 && at(i + 2) == 123 {
                        // A named Unicode escape owns its braces.
                        i += 3
                        while i < n && units[i] != 125 && units[i] != s.quote && !newline(units[i]) { i += 1 }
                        if at(i) == 125 { i += 1 }
                    } else if next == 123 || next == 125 {
                        i += 1
                    } else {
                        i = min(n, i + (next == 13 && at(i + 2) == 10 ? 3 : 2))
                    }
                } else { i += 1 }
            case .format(let s):
                if s.width == 1 && newline(c) {
                    // Recover from a partially typed format specifier without
                    // masking subsequent statements in the editor.
                    emit(segment, .string, origin: s.origin)
                    while case .format(let parent) = frames.last, parent.origin == s.origin {
                        frames.removeLast()
                    }
                    frames.removeLast()
                } else if c == 123 || c == 125 {
                    emit(segment, .string, origin: s.origin)
                    if c == 123 { frames.append(.field(s, 0)) }
                    else { frames.removeLast() }
                    i += 1
                    segment = i
                } else { i += 1 }
            case .field, nil:
                if c == 35 {
                    let start = i
                    while i < n && !newline(units[i]) { i += 1 }
                    emit(start, .comment)
                } else if let s = stringStart() {
                    segment = s.origin
                    frames.append(.literal(s))
                } else {
                    if case .field(let s, let depth) = frames.last {
                        let top = frames.count - 1
                        switch c {
                        case 125 where depth == 0:
                            frames.removeLast()
                            segment = i + 1
                        case 58 where depth == 0, 33 where depth == 0 && at(i + 1) != 61:
                            frames[top] = .format(s)
                            segment = i
                        case 40, 91, 123: frames[top] = .field(s, depth + 1)
                        case 41, 93, 125: frames[top] = .field(s, max(0, depth - 1))
                        default: break
                        }
                    }
                    i += 1
                }
            }
        }
        switch frames.last {
        case .literal(let s), .format(let s): emit(segment, .string, origin: s.origin)
        default: break
        }
        return String(decoding: mask, as: UTF16.self)
    }
}
