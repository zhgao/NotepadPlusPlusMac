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
        check("oUtPuT INSERTED.id, deleted.x", .sql, [("oUtPuT", .keyword), ("INSERTED", .keyword), ("deleted", .keyword)])
        check("# if 42\ndef f():\n  return '中文'", .python, [("# if 42", .comment), ("def", .keyword), ("return", .keyword), ("'中文'", .string)])
        check("const x = \"if //\"; // return", .javascript, [("const", .keyword), ("\"if //\"", .string), ("// return", .comment)])
        check("{\"x\": true, \"y\": -12}", .json, [("\"x\"", .string), ("true", .keyword), ("\"y\"", .string), ("12", .number)])
        check("let 文 = \"// if\" // var 1\nfunc f() { return 42 }", .swift, [("let", .keyword), ("\"// if\"", .string), ("// var 1", .comment), ("func", .keyword), ("return", .keyword), ("42", .number)])
        check("int x = 'a'; /* return */ return 1;", .c, [("int", .keyword), ("'a'", .string), ("/* return */", .comment), ("return", .keyword), ("1", .number)])
        check("template<class T> constexpr auto x = 0;", .cpp, [("template", .keyword), ("class", .keyword), ("constexpr", .keyword), ("auto", .keyword), ("0", .number)])
        check("public class A { String s = \"class\"; // void\n}", .java, [("public", .keyword), ("class", .keyword), ("\"class\"", .string), ("// void", .comment)])
        check("package main\nfunc main() { s := `// hi\nif`; return }", .go, [("package", .keyword), ("func", .keyword), ("`// hi\nif`", .string), ("return", .keyword)])
        check("let s = \"\"\"\n// if\n\"\"\"", .swift, [("let", .keyword), ("\"\"\"\n// if\n\"\"\"", .string)])
        for (name, language): (String, SyntaxLanguage) in [("Main.SWIFT", .swift), ("x.c", .c), ("x.hpp", .cpp), ("A.java", .java), ("main.go", .go)] { precondition(SyntaxLanguage.detect(URL(fileURLWithPath: name)) == language) }
        precondition(SyntaxLanguage.detect(URL(fileURLWithPath: "FILE.SQL")) == .sql)
        precondition(SyntaxHighlighter.tokens(in: "SELECT 1", language: .plain).isEmpty)
        print("Syntax highlighting tests passed")
    }
}
