import Foundation

@main struct JavaScriptRegexTests {
    static func main() {
        func literals(_ source: String) -> [String] {
            let text = source as NSString
            return SyntaxHighlighter.tokens(in: source, language: .javascript)
                .filter { $0.kind == .string }.map { text.substring(with: $0.range) }
        }
        let pattern = #"/[})/\]]+\//gi"#
        for prefix in [
            "if (ok)", "while (fn(a, (b)))", "for (;;) ", "with (obj)", "else", "do",
            "if /* a */ (a && b) /* b */", "if (ok) { foo() }", "try {} catch (e) {}",
            "try {} catch {}", "function f(x = fn()) {}", "function* g() {}",
            "export default async function f() {}", "fn(...", "const a = [...",
            "for (const value of", "for await (const value of", "const fn = x =>",
            "const obj = { value:", "return", "throw", "case", "x /", "x /=", "yield"
        ] {
            for separator in [" ", "\u{00a0}", "\u{feff}"] {
                let source = prefix + separator + pattern + ".test(value)"
                precondition(literals(source) == [pattern], source)
            }
        }
        for value in [
            "x", "async", "x++", "x--", "(x)", "fn(a, f(b))", "obj.if(x)", "obj?.while(x)",
            "a.return", "obj /* ok */ . /* ok */ throw", "array[0]", "this.new",
            "const obj = {}", "const f = function () {}", "const f = function named(a) {}",
            "const f = () => {}", "let x = (a ? {} : {})", "let of = 3; of"
        ] {
            let source = value + " / 2 / 3"
            precondition(literals(source).isEmpty, source)
        }
        for newline in ["\r", "\n", "\r\n"] {
            let source = [
                "function f(x) {",
                "  if (check(x)) // before regex",
                "    /[}]/.test(x);",
                "  return `ok ${x.map(y => {",
                "    if (y) /[})]/.test(y);",
                "    return y / 2 / 3;",
                "  })}`;",
                "}"
            ].joined(separator: newline)
            let ns = source as NSString
            let tokens = SyntaxHighlighter.tokens(in: source, language: .javascript)
            precondition(literals(source) == ["/[}]/", "`ok $", "/[})]/", "`"])
            let blocks = FoldBlock.parse(source, language: .javascript, tokens: tokens)
            precondition(blocks.contains { $0.line == 0 && $0.last == 7 })
            precondition(blocks.contains { $0.line == 3 && $0.last == 6 })
            let first = ns.range(of: "{").location, last = ns.length - 1
            precondition(BracketMatching.match(in: source, at: first, language: .javascript)?.location == last)
            precondition(BracketMatching.match(in: source, at: last, language: .javascript)?.location == first)
            precondition(BracketMatching.match(in: source, at: ns.range(of: "[}]").location + 1, language: .javascript) == nil)
            precondition(literals("if (x) /unfinished" + newline + "return /ok/") == ["/ok/"])
        }
        let nested = "if (" + String(repeating: "f(", count: 5000) + "x" + String(repeating: ")", count: 5001)
        precondition(literals(nested + " /ok/") == ["/ok/"])
    }
}
