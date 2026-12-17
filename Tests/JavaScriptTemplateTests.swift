import Foundation

@main struct JavaScriptTemplateTests {
    static func main() {
        func parts(_ input: String, _ kind: SyntaxHighlighter.Kind) -> [String] {
            let tokens = SyntaxHighlighter.tokens(in: input, language: .javascript)
            var end = 0
            for token in tokens {
                precondition(token.range.location >= end && token.range.length > 0)
                end = NSMaxRange(token.range)
            }
            return tokens.filter { $0.kind == kind }.map { (input as NSString).substring(with: $0.range) }
        }
        let nested = #"const x = tag`🙂 if ${fn({a: `inner ${true}`, b: '}', c: /* } */ /[}/]x\/y/gi}, 42)} false`; return 7"#
        precondition(parts(nested, .keyword) == ["const", "true", "return"])
        precondition(parts(nested, .number) == ["42", "7"])
        precondition(parts(nested, .comment) == ["/* } */"])
        precondition(parts(nested, .string).contains(#"/[}/]x\/y/gi"#))
        let ns = nested as NSString
        let a = ns.range(of: "{fn").location, b = ns.range(of: "} false").location
        precondition(BracketMatching.match(in: nested, at: a, language: .javascript)?.location == b)
        precondition(BracketMatching.match(in: nested, at: b, language: .javascript)?.location == a)
        let escaped = #"`\${false} \` \\${true} ${null}`"#
        precondition(parts(escaped, .keyword) == ["true", "null"])
        let division = #"`${x++ / 2 / 3} ${"abc" / 4 / 5} ${i / 6 / 7}`"#
        precondition(parts(division, .number) == ["2","3","4","5","6","7"])
        let multi = """
        function f() {
          return `hello
            ${items.map(x => {
              // }
              return /}/.test(x) ? `值${x}` : null
            })}
          end`
        }
        """.replacingOccurrences(of: "\n", with: "\r\n")
        let tokens = SyntaxHighlighter.tokens(in: multi, language: .javascript)
        let blocks = FoldBlock.parse(multi, language: .javascript, tokens: tokens)
        precondition(blocks.contains { $0.line == 0 && $0.last == 7 })
        precondition(blocks.contains { $0.line == 1 && $0.last == 6 && $0.level == 2 })
        precondition(blocks.contains { $0.line == 2 && $0.last == 5 && $0.level == 3 })
        precondition(parts(multi, .keyword) == ["function","return","return","null"])
        precondition(parts("`unfinished ${true", .keyword) == ["true"])
        let deep = String(repeating: "`${", count: 3000) + "null" + String(repeating: "}`", count: 3000)
        precondition(parts(deep, .keyword) == ["null"])
    }
}
