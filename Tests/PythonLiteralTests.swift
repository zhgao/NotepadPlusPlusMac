import Foundation

@main struct PythonLiteralTests {
    static func main() {
        func parts(_ text: String, _ kind: SyntaxHighlighter.Kind) -> [String] {
            let ns = text as NSString
            let tokens = SyntaxHighlighter.tokens(in: text, language: .python)
            var previous = 0
            for token in tokens {
                precondition(token.range.location >= previous && token.range.length > 0 && NSMaxRange(token.range) <= ns.length)
                previous = NSMaxRange(token.range)
            }
            return tokens.filter { $0.kind == kind }.map { ns.substring(with: $0.range) }
        }
        let nested = #"return f"🙂 {{False 7}} {f"{row["key"] if x != 4 else None}"} {n!r:>{width}.{2}f}""#
        precondition(parts(nested, .keyword) == ["return", "if", "else", "None"])
        precondition(parts(nested, .number) == ["4", "2"])
        precondition(parts(nested, .string).contains("\"key\""))
        precondition(parts(nested, .string).contains("!r:>"))
        let ns = nested as NSString
        let start = ns.range(of: "{n!").location, end = ns.length - 2
        precondition(BracketMatching.match(in: nested, at: start, language: .python)?.location == end)
        precondition(BracketMatching.match(in: nested, at: end, language: .python)?.location == start)
        precondition(BracketMatching.match(in: nested, at: ns.range(of: "{{").location, language: .python) == nil)
        let escapes = #"f'\N{LEFT CURLY BRACKET} {42}' RF'\{True}' br'{False}' t'{None}'"#
        precondition(parts(escapes, .number) == ["42"])
        precondition(parts(escapes, .keyword) == ["True", "None"])
        precondition(parts(#"f"{a[1:2]} { {'a': 3} } {(v:=4)} {x:03d}""#, .number) == ["1","2","3","4"])
        for separator in ["\n","\r","\r\n"] {
            let text = [
                "def render(x):", "    s = f\"\"\"hello", "literal # False 12", "{(",
                "    x if True else 2  # } ignore", ")}", "end\"\"\"", "    return s", "outside = 0"
            ].joined(separator: separator)
            precondition(parts(text, .keyword) == ["def","if","True","else","return"])
            precondition(parts(text, .number) == ["2","0"])
            precondition(parts(text, .comment) == ["# } ignore"])
            let blocks = FoldBlock.parse(text, language: .python, tokens: SyntaxHighlighter.tokens(in: text, language: .python))
            for (a,b) in [(0,7),(1,6),(3,5)] { precondition(blocks.contains { $0.line == a && $0.last == b }) }
            precondition(parts("f'{x:{y:" + separator + "return True", .keyword) == ["return", "True"])
            let escaped = "b'first\\" + separator + "# second' # third"
            precondition(parts(escaped, .comment) == ["# third"])
            precondition(parts("'unfinished" + separator + "return 1", .keyword) == ["return"])
        }
        let deep = String(repeating: "f'{", count: 3000) + "True" + String(repeating: "}'", count: 3000)
        precondition(parts(deep, .keyword) == ["True"])
        precondition(parts("f'{x if True", .keyword) == ["if", "True"])
        checkPartialInput()
    }

    // Fixed seed for reproducible mixtures of unfinished fields, quotes and Unicode.
    private static func checkPartialInput() {
        var state: UInt64 = 1551
        let pieces = ["f'", "rf\"", "t'''", "{}", "{", "}", ":", "!", "=", "(", ")", "[", "]", "#", "💡", "字", "\r\n", "\n", "if ", "\\", " ", "42", "'"]
        for _ in 0..<12000 {
            var text = ""
            for _ in 0..<60 {
                state = state &* 6364136223846793005 &+ 1
                text += pieces[Int(state >> 32) % pieces.count]
            }
            let units = Array(text.utf16)
            var tokens = [SyntaxHighlighter.Token]()
            let mask = SyntaxHighlighter.maskedPython(units, tokens: &tokens)
            var pos = 0
            for t in tokens {
                precondition(t.range.location >= pos && t.range.length > 0)
                pos = NSMaxRange(t.range)
                precondition(pos <= units.count)
            }
            precondition(mask.utf16.count == units.count)
        }
    }
}
