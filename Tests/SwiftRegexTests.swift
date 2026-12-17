import Foundation

@main struct SwiftRegexTests {
    static func main() {
        func parts(_ source: String, _ kind: SyntaxHighlighter.Kind) -> [String] {
            let tokens = SyntaxHighlighter.tokens(in: source, language: .swift)
            var last = 0
            for token in tokens {
                precondition(token.range.location >= last && token.range.length > 0)
                last = NSMaxRange(token.range)
            }
            return tokens.filter { $0.kind == kind }.map { (source as NSString).substring(with: $0.range) }
        }
        let bare = #"/[)](true|false){1,3}foo\/bar/"#
        let extended = ####"##/https?://example.org/#topic/##"####
        let line = "let a = " + bare + "; let b = " + extended + "; return 42 // ok"
        precondition(parts(line, .string) == [bare, extended])
        precondition(parts(line, .keyword) == ["let", "let", "return"])
        precondition(parts(line, .comment) == ["// ok"])
        precondition(parts(line, .number) == ["42"])
        let nested = ####"let s = "🙂 \(String(describing: /[)]/)) \(fn(#/[/]true/#))"; return 12"####
        precondition(parts(nested, .keyword) == ["let", "return"])
        let ns = nested as NSString
        let a = ns.range(of: "(String").location
        let b = ns.range(of: ")) ").location + 1
        precondition(BracketMatching.match(in: nested, at: a, language: .swift)?.location == b)
        precondition(BracketMatching.match(in: nested, at: b, language: .swift)?.location == a)
        precondition(BracketMatching.match(in: nested, at: ns.range(of: "[)]").location, language: .swift) == nil)
        let block = ####"""
        func test() {
            let r = #/
                # comment } // return
                (?<word> \w+) [)] /* foo
                /#
            return true
        }
        """####
        for eol in ["\n", "\r", "\r\n"] {
            let input = block.replacingOccurrences(of: "\n", with: eol)
            precondition(parts(input, .comment).isEmpty)
            precondition(parts(input, .keyword) == ["func", "let", "return", "true"])
            let folds = FoldBlock.parse(input, language: .swift, tokens: SyntaxHighlighter.tokens(in: input, language: .swift))
            precondition(folds.contains { $0.line == 0 && $0.last == 6 && $0.level == 1 })
            precondition(folds.contains { $0.line == 1 && $0.last == 4 && $0.level == 2 })
            let source = input as NSString
            let open = source.range(of: "{").location
            precondition(BracketMatching.match(in: input, at: open, language: .swift)?.location == source.length - 1)
        }
        for sample in ["let x = 1 / 2 / 3", "let x = 1/2/3", "let x = 1 /2/3",
                       "let x = foo(/a) + foo(/b)", "let x = array.reduce(1, /) / 5",
                       "infix operator /^/", "func /^/ (a: Int) {}", "x+/y/", "let x = /abc /",
                       "let x = / abc/", "let x = /0 // trailing", "let x = /0 /* hi */",
                       "let x = /abc\nreturn 2", "let x = #/\ntrue\nreturn 2"] {
            precondition(parts(sample, .string).isEmpty, sample)
        }
        for sample in ["return /nil/", "let r = /* comment */ /nil/", "fn(/nil/)", "x + /nil/", "let r = ^^/nil/"] {
            precondition(parts(sample, .string) == ["/nil/"], sample)
        }
        let unfinishedLine = String(repeating: "#/word ", count: 5000) + "\nlet next = #/true/#"
        precondition(parts(unfinishedLine, .string) == ["#/true/#"])
        let incomplete = String(repeating: "let broken = #/\n", count: 5000) + "return true"
        precondition(parts(incomplete, .keyword).suffix(2) == ["return", "true"])
    }
}
