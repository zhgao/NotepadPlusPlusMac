import Foundation

@main struct JavaScriptClassTests {
    static func main() {
        func check(_ source: String, _ expected: [String]) {
            let ns = source as NSString
            let literals = SyntaxHighlighter.tokens(in: source, language: .javascript)
                .filter { $0.kind == .string }.map { ns.substring(with: $0.range) }
            precondition(literals == expected, "\(source) got \(literals)")
        }
        let pattern = "/[})]/g"
        for declaration in [
            "class Log {}", "export default class {}", "class Log extends Parent {}",
            "class Log extends mix({a: 1}, () => ({})) { method() {} }",
            "class Log extends registry[lookup({})] {}",
            "class Log extends (class extends Root {}) {}",
            "class Log extends class {} {}", "class Log extends base.mixin(class X {}) {}"
        ] {
            check(declaration + " " + pattern + ".test(s)", [pattern])
        }
        for value in [
            "const C = class {}", "const C = class Named extends mix({}) {}",
            "const C = class extends (class {}) {}", "obj.class", "obj?.break", "obj.debugger",
            "const data = {class: 1}", "const value = fn()", "let n = 42"
        ] {
            check(value + "\n / 2 / 3", [])
        }
        for newline in ["\n", "\r", "\r\n", "\u{2028}", "\u{2029}"] {
            for keyword in ["break", "continue", "break outer", "continue outer", "debugger"] {
                for separator in [newline, " /*" + newline + "*/ ", " // comment" + newline] {
                    check(keyword + separator + pattern + ".test(s)", [pattern])
                }
            }
            check("fn()" + newline + "class X {} " + pattern + ".test(s)", [pattern])
            check("for (const x" + newline + "of /x/.exec(s)) {}", ["/x/"])
            check("return" + newline + "{} " + pattern + ".test(s)", [pattern])
            check("return /* no break */ {} / 2 / 3", [])
        }
        for newline in ["\n", "\r", "\r\n"] {
            let source = [
                "function f() {", "  class X extends mix({}) {", "    method() {",
                "      while (ok) {", "        break /*", "        */ /[}]/.test(s)",
                "      }", "    }", "  }", "  /[}]/.test(s)", "}"
            ].joined(separator: newline)
            check(source, ["/[}]/", "/[}]/"])
            let ns = source as NSString
            let open = ns.range(of: "{").location, end = ns.length - 1
            precondition(BracketMatching.match(in: source, at: open, language: .javascript)?.location == end)
            precondition(BracketMatching.match(in: source, at: end, language: .javascript)?.location == open)
            let tokens = SyntaxHighlighter.tokens(in: source, language: .javascript)
            let blocks = FoldBlock.parse(source, language: .javascript, tokens: tokens)
            for (a,b) in [(0,10), (1,8), (2,7), (3,6)] {
                precondition(blocks.contains { $0.line == a && $0.last == b })
            }
        }
        check("class X extends tag`a${{x:1}}` {} /ok/", ["`a$", "`", "/ok/"])
        let deep = String(repeating: "class X extends (", count: 2000) + "Base" + String(repeating: ") {}", count: 2000)
        check(deep + " /ok/", ["/ok/"])
    }
}
