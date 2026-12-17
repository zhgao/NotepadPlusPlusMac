import Foundation

@main struct SwiftInterpolationTests {
    static func main() {
        func parts(_ input: String, _ kind: SyntaxHighlighter.Kind) -> [String] {
            let tokens = SyntaxHighlighter.tokens(in: input, language: .swift)
            var end = 0
            for token in tokens {
                precondition(token.range.location >= end && token.range.length > 0)
                end = NSMaxRange(token.range)
            }
            return tokens.filter { $0.kind == kind }.map { (input as NSString).substring(with: $0.range) }
        }
        let nested = ####"let s = "🙂 \(fn(") return", "inner \(true)", /* ) */ 42)) false"; return 7"####
        precondition(parts(nested, .keyword) == ["let", "true", "return"])
        precondition(parts(nested, .number) == ["42", "7"])
        precondition(parts(nested, .comment) == ["/* ) */"])
        let text = nested as NSString
        let open = text.range(of: "(fn").location, close = text.range(of: ") false").location
        precondition(BracketMatching.match(in: nested, at: open, language: .swift)?.location == close)
        precondition(BracketMatching.match(in: nested, at: close, language: .swift)?.location == open)
        let raw = ####"let x = ##"\(false) \#(nil) \##(true) text \##(123)"##; return 4"####
        precondition(parts(raw, .keyword) == ["let", "true", "return"])
        precondition(parts(raw, .number) == ["123", "4"])
        let escaped = ####"let y = "\\(true) \(false) \(nil)""####
        precondition(parts(escaped, .keyword) == ["let", "false", "nil"])
        let multi = ####"""
        func f() {
          let x = #"""
          before \#(call(
            // )
            7, "}" /* ) */
          )) after if
          """#
          return x
        }
        """####
        let input = multi.replacingOccurrences(of: "\n", with: "\r\n")
        precondition(parts(input, .keyword) == ["func", "let", "return"])
        precondition(parts(input, .comment) == ["// )", "/* ) */"])
        let blocks = FoldBlock.parse(input, language: .swift, tokens: SyntaxHighlighter.tokens(in: input, language: .swift))
        precondition(blocks.first?.last == 8 && blocks.contains { $0.line == 2 && $0.last == 5 })
        precondition(blocks.contains { $0.line == 1 && $0.last == 6 && $0.level == 2 })
        precondition(blocks.contains { $0.line == 2 && $0.level == 3 })
        let incomplete = ####"let x = "a \(true)"####
        precondition(parts(incomplete, .keyword) == ["let", "true"])
        let deep = String(repeating: "\"\\(", count: 3000) + "nil" + String(repeating: ")\"", count: 3000)
        precondition(parts(deep, .keyword) == ["nil"])
    }
}
