import Foundation

@main struct Tests {
    static func main() {
        var failures = 0
        func check(_ language: SyntaxLanguage, _ source: String, _ expected: [String]) {
            let text = source as NSString
            let tokens = SyntaxHighlighter.tokens(in: source, language: language)
            let actual = tokens.map { text.substring(with: $0.range) }
            if actual != expected { print("Unexpected", language, actual); failures += 1 }
        }
        let nested = "/* 😀 /* inner */ SELECT 1 ) */"
        let dollar = "$body$BEGIN; ' ) --\r\nEND $body$"
        let oracle = "q'[it's ; ) -- SELECT]'"
        check(.sql, "SELECT \(dollar), \(oracle) \(nested) FROM t", ["SELECT", dollar, oracle, nested, "FROM"])
        check(.sql, "go 2 -- split\r\nSELECT [GO], 'GO', go FROM t\rGO /* end */\nGO",
              ["go", "2", "-- split", "SELECT", "[GO]", "'GO'", "FROM", "GO", "/* end */", "GO"])
        check(.sql, "GO;\nGO 0\nGO bad\nGO3\n/* GO */", ["0", "/* GO */"])
        check(.sql, "INSERT INTO #temp ([from]],x], n) VALUES ('甲', 12); # SELECT",
              ["INSERT", "INTO", "[from]],x]", "VALUES", "'甲'", "12", "# SELECT"])
        check(.sql, "INSERT TOP ((10)) PERCENT #t (n) VALUES (3); SELECT f(1) #comment",
              ["INSERT", "TOP", "10", "PERCENT", "VALUES", "3", "SELECT", "1", "#comment"])
        check(.sql, "SELECT a #>> '{x}' FROM #t WHERE id = 2", ["SELECT", "'{x}'", "FROM", "WHERE", "2"])
        check(.sql, "SELECT $tag$unfinished -- END", ["SELECT", "$tag$unfinished -- END"])
        check(.swift, "\(nested) let s = 7", [nested, "let", "7"])
        let raw = "##\"quotes \" // return { 😀\"##"
        check(.swift, "let s = \(raw); return 1", ["let", raw, "return", "1"])
        let multiline = "#\"\"\"\n\"\"\" /* not comment */\n\"\"\"#"
        check(.swift, "let s = \(multiline)\nfunc f() {}", ["let", multiline, "func"])
        let cpp = "R\"delim( \" // } class\n hello )delim\""
        check(.cpp, "auto s = \(cpp); return 4;", ["auto", cpp, "return", "4"])
        check(.cpp, "int x = 1'000; return x;", ["int", "1'000", "return"])
        check(.swift, "let x = #\"raw \\#\" quote\"# // end", ["let", "#\"raw \\#\" quote\"#", "// end"])
        check(.sql, "SELECT 1\r# hidden 2\rFROM t", ["SELECT", "1", "# hidden 2", "FROM"])
        if failures > 0 { exit(1) }
        let statement = "INSERT INTO t (label, n) VALUES (\(dollar), 7);"
        let ns = statement as NSString
        let hit = SQLColumnHighlighter.match(statement, position: ns.range(of: "label").location, allowValue: false)
        precondition(hit?.values == [ns.range(of: dollar)])
        let sql = "BEGIN\n SELECT (\(oracle)) \(nested)\nEND;"
        let tokens = SyntaxHighlighter.tokens(in: sql, language: .sql)
        precondition(FoldBlock.parse(sql, language: .sql, tokens: tokens).map(\.last) == [2])
        let bracket = BracketMatching.match(in: sql, at: (sql as NSString).range(of: "(").location, language: .sql)
        precondition(bracket?.location == (sql as NSString).range(of: ") /*").location)
        print("SQL dialects, Swift and C++ raw literals, nested comments and structural boundaries passed")
    }
}
