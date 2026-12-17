import Foundation

@main struct SQLBatchTests {
    static func main() {
        func verify(_ sql: String, _ needle: String, _ expected: [String], reverse: Bool = false) {
            let text = sql as NSString
            let range = text.range(of: needle, options: .backwards)
            precondition(range.location != NSNotFound)
            let hit = SQLColumnHighlighter.match(sql, position: range.location, allowValue: reverse)
            precondition((hit?.values.map { text.substring(with: $0) } ?? []) == expected, sql)
            if !expected.isEmpty {
                precondition(hit?.column == text.range(of: "[标签]", options: .backwards), sql)
            }
        }
        let first = "INSERT INTO t (id, [标签]) VALUES (0, N'旧🙂')"
        let ctes = """
        WITH [src] (id, label) AS (SELECT 1, N'), GO; 🙂'),
             nextSet AS (SELECT COALESCE(id, (2)) FROM [src] /* ) */)
        """
        let second = "INSERT TOP ((SELECT COUNT(*) FROM nextSet)) PERCENT #t (id, [标签]) OUTPUT INSERTED.id INTO @log (audit) VALUES (1, N'甲'), (2, N'乙')"
        for eol in ["\n", "\r", "\r\n"] {
            for separator in ["GO", " gO  2 -- 批次", "/*导入*/ Go /* next */", "\tGO\t003\t", "GO/* note */"] {
                let sql = [first, separator, ctes, second, "GO", "SELECT 1"].joined(separator: eol)
                verify(sql, "[标签]", ["N'甲'", "N'乙'"])
                verify(sql, "乙", ["N'乙'"], reverse: true)
                verify(sql, "audit", [], reverse: true)
                verify(sql, "nextSet", [], reverse: true)
                let prior = SQLColumnHighlighter.match(sql, position: (sql as NSString).range(of: "旧").location, allowValue: true)
                precondition(prior?.values == [(sql as NSString).range(of: "N'旧🙂'")])
            }
        }
        for separator in [" ", "\n", "\r", "\r\n  ", " /* INSERT fake */ "] {
            let sql = first + separator + second
            verify(sql, "[标签]", ["N'甲'", "N'乙'"])
            verify(sql, "乙", ["N'乙'"], reverse: true)
            let text = sql as NSString
            let firstHit = SQLColumnHighlighter.match(sql, position: text.range(of: "旧").location, allowValue: true)
            precondition(firstHit?.column == text.range(of: "[标签]") && firstHit?.values == [text.range(of: "N'旧🙂'")])
        }
        verify(ctes + " SELECT * FROM nextSet\n" + second, "[标签]", ["N'甲'", "N'乙'"])
        verify("SELECT 1\n" + second, "甲", ["N'甲'"], reverse: true)
        verify(first + "\n" + ctes + "\n" + second, "[标签]", ["N'甲'", "N'乙'"])
        verify("INSERT INTO t\nWITH (TABLOCK) ([标签]) VALUES (42)", "[标签]", ["42"])
        let modified = """
        WITH first AS (INSERT INTO t (id, label) VALUES (1, '🙂') RETURNING *),
        other AS MATERIALIZED (INSERT INTO u (id, [标签]) VALUES (2, concat('a,b', '乙')), (3, '丙') RETURNING id)
        INSERT INTO log (code) VALUES (99)
        """
        verify(modified, "[标签]", ["concat('a,b', '乙')", "'丙'"])
        verify(modified, "乙", ["concat('a,b', '乙')"], reverse: true)
        verify(modified, "RETURNING", [], reverse: true)
        let data = modified as NSString
        for (value, column) in [("🙂", "label"), ("99", "code")] {
            let hit = SQLColumnHighlighter.match(modified, position: data.range(of: value).location, allowValue: true)
            precondition(hit?.column == data.range(of: column))
        }
        verify("WITH s AS (SELECT 'INSERT INTO t ([标签]) VALUES (42)') SELECT 1", "[标签]", [])
        verify("WITH s AS (INSERT INTO t ([标签]) SELECT 42 RETURNING *) INSERT INTO u (id) VALUES (9)", "[标签]", [])
        let nested = """
        WITH outerSet AS NOT MATERIALIZED (
            WITH RECURSIVE s(x) AS (SELECT '🙂), ('),
            mid AS (
                WITH seed AS (SELECT 1 /* ) */)
                INSERT INTO t (id, [标签]) VALUES (1, '甲'), (2, '乙') RETURNING *
            )
            INSERT INTO u (id, middleCol) VALUES (3, '丙') RETURNING *
        )
        INSERT INTO v (id, outerCol) VALUES (4, '丁')
        """
        verify(nested, "[标签]", ["'甲'", "'乙'"])
        verify(nested, "乙", ["'乙'"], reverse: true)
        verify(nested, "🙂", [], reverse: true)
        let source = nested as NSString
        for (value, column) in [("'丙'", "middleCol"), ("'丁'", "outerCol")] {
            let hit = SQLColumnHighlighter.match(nested, position: source.range(of: value).location, allowValue: true)
            precondition(hit?.column == source.range(of: column) && hit?.values == [source.range(of: value)])
        }
        verify("WITH s AS (WITH q AS (SELECT 1) INSERT INTO t ([标签]) VALUES (42) RETURNING *", "[标签]", [])
        verify("WITH s AS (WITH q AS (SELECT 1) INSERT INTO t ([标签])) INSERT INTO u (b) VALUES (42)", "[标签]", [])
        let deep = String(repeating: "WITH s AS (", count: 4096)
            + "INSERT INTO t ([标签]) VALUES (42) RETURNING *"
            + String(repeating: ") SELECT * FROM s", count: 4096)
        verify(deep, "[标签]", ["42"])
        verify(deep, "42", ["42"], reverse: true)
        for bad in ["GO;", "GO 0", "GO -1", "GO 2 x", "GO3", "GOTO", "[GO]", "SELECT GO", "GO + 2",
                    "-- GO", "/*\nGO\n*/", "SELECT 'x\nGO\ny'", "SELECT $$\nGO\n$$", "SELECT [\nGO\n]"] {
            let sql = first + "\n" + bad + "\n" + second
            let result = SQLLexer.scan(Array(sql.utf16), position: (sql as NSString).range(of: "旧").location)!
            precondition(result.hi == (bad == "GO;" ? (first + "\nGO").utf16.count : sql.utf16.count), bad)
        }
        verify("; WITH s AS (SELECT 1) INSERT TOP (1) INTO dbo.t ([标签]) VALUES (42)", "[标签]", ["42"])
        verify("WITH s AS (SELECT 1) INSERT @t ([标签]) VALUES (42)", "[标签]", ["42"])
        verify("WITH s AS (SELECT 1) SELECT * FROM s", "SELECT", [])
        verify("WITH RECURSIVE s(x) AS NOT MATERIALIZED (SELECT 1) INSERT INTO t ([标签]) VALUES (42)", "42", ["42"], reverse: true)
        verify("WITH s AS (INSERT INTO t ([标签]) VALUES (42) RETURNING *) SELECT * FROM s", "[标签]", ["42"])
        verify("WITH s AS (SELECT 1) INSERT OR REPLACE INTO t ([标签]) VALUES (42)", "[标签]", ["42"])
        verify("WITH s AS (SELECT 1) INSERT INTO t ([标签]) SELECT 1 FROM s", "[标签]", [])
        verify("WITH x AS (SELECT 1), y AS (SELECT 2) INSERT TOP(2) INTO t ([标签]) VALUES (1),(2)", "[标签]", ["1", "2"])
        verify("WITH s AS (SELECT 1 INSERT TOP (1) t ([标签]) VALUES (42)", "[标签]", [])
        verify("INSERT INTO t ([标签])\nGO\nVALUES (42)", "[标签]", [])
        verify(first + "\nGO /*跨行\n注释*/\n" + second, "[标签]", ["N'甲'", "N'乙'"])
    }
}
