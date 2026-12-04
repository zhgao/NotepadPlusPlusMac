import Foundation

@main struct Tests {
    static func main() {
        func check(_ text: String, _ language: SyntaxLanguage, _ expected: [(String, SyntaxHighlighter.Kind)]) {
            let ns = text as NSString
            let actual = SyntaxHighlighter.tokens(in: text, language: language).map { (ns.substring(with: $0.range), $0.kind) }
            precondition(actual.count == expected.count, "Unexpected tokens: \(actual)")
            for (a, e) in zip(actual, expected) { precondition(a.0 == e.0 && a.1 == e.1, "Unexpected token: \(a)") }
        }
        check("SELECT 'from 42', x FROM t -- WHERE 5", .sql, [("SELECT", .keyword), ("'from 42'", .string), ("FROM", .keyword), ("-- WHERE 5", .comment)])
        check("# if 42\ndef f():\n  return '中文'", .python, [("# if 42", .comment), ("def", .keyword), ("return", .keyword), ("'中文'", .string)])
        check("const x = \"if //\"; // return", .javascript, [("const", .keyword), ("\"if //\"", .string), ("// return", .comment)])
        check("{\"x\": true, \"y\": -12}", .json, [("\"x\"", .string), ("true", .keyword), ("\"y\"", .string), ("12", .number)])
        precondition(SyntaxLanguage.detect(URL(fileURLWithPath: "FILE.SQL")) == .sql)
        precondition(SyntaxHighlighter.tokens(in: "SELECT 1", language: .plain).isEmpty)
        print("Syntax highlighting tests passed")
    }
}
