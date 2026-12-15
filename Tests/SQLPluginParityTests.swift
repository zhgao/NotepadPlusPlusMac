import Foundation

// SQL scenarios from zhgao/npp-sql-column-highlighter @19707da, tests/test_highlighter.cpp.
@main struct Tests {
    static func main() {
        var failures = 0
        func check(_ sql: String, _ needle: String, _ column: String? = nil,
                   _ values: [String] = [], reverse: Bool = false) {
            let text = sql as NSString
            let position = text.range(of: needle).location
            precondition(position != NSNotFound)
            let hit = SQLColumnHighlighter.match(sql, position: position, allowValue: reverse)
            var limit = text.length
            let expected = values.reversed().map { token -> NSRange in
                let range = text.range(of: token, options: .backwards, range: NSRange(location: 0, length: limit))
                precondition(range.location != NSNotFound)
                limit = range.location
                return range
            }
            if hit.map({ $0.column }) != column.map({ text.range(of: $0) }) ||
                (hit?.values ?? []) != Array(expected.reversed()) {
                print("Mismatch at", needle, "in", sql)
                failures += 1
            }
        }
        let basic = "INSERT INTO users (id, name, email) VALUES (1, '张三', 'zhang@example.com');"
        check(basic, "name", "name", ["'张三'"])
        check(basic, "zhang@", "email", ["'zhang@example.com'"], reverse: true)
        check(basic, "email", "email", ["'zhang@example.com'"], reverse: true)
        let nested = """
        INSERT INTO t (
          a,
          b
        ) VALUES (
          func(1, 2),
          'x, y'
        ),
        (
          3,
          'it''s'
        );
        """
        check(nested, "b", "b", ["'x, y'", "'it''s'"])
        check(nested, "it''s", "b", ["'it''s'"], reverse: true)
        check("hello world, just text", "world")
        check("INSERT INTO t VALUES (1, 2);", "1", reverse: true)
        check("SELECT 1;\nINSERT INTO t (a) VALUES (10);", "a", "a", ["10"])
        check("/* comment; ( */\nINSERT INTO t (a, b) -- tail comment\nVALUES (1, 'v');", "b", "b", ["'v'"])
        check("INSERT INTO t (a, b) SELECT a, b FROM s;", "a")
        let user = "INSERT INTO user (id, name, age)\nVALUES\n(1, '张三', 25),\n(2, '李四', 30);"
        check(user, "id", "id", ["1", "2"])
        check(user, "name", "name", ["'张三'", "'李四'"])
        check(user, "age", "age", ["25", "30"])
        check(user, "张三", "name", ["'张三'"], reverse: true)

        let comments = "INSERT INTO t (id /*key*/, /*caption*/ name) VALUES (1, /*a,;*/ '张,三' /*tail*/), (2, -- note\r\n '李四');"
        check(comments, "name", "name", ["'张,三'", "'李四'"])
        check(comments, "李四", "name", ["'李四'"], reverse: true)
        check(comments, "caption")
        check(comments, "tail", reverse: true)
        let expr = "INSERT INTO t (x) VALUES (f(1, /*nested /* */ ; */ 2));"
        check(expr, "x", "x", ["f(1, /*nested /* */ ; */ 2)"])
        check(expr, "nested", reverse: true)
        check("INSERT INTO t (x) SELECT * FROM (VALUES (42)) AS s;", "x")
        check("INSERT INTO t (x,y) VALUES (1);", "x")
        check("INSERT INTO t (x,y) VALUES (1, /*empty*/);", "y")
        check("INSERT IGNORE INTO t (x) VALUE ('#tag');", "x", "x", ["'#tag'"])
        check("INSERT OR REPLACE INTO t (x) VALUES (7);", "x", "x", ["7"])
        check("INSERT INTO #temp ([a]],b], [n]) VALUES (1, 2);", "[n]", "[n]", ["2"])
        check("INSERT INTO t (x) OVERRIDING SYSTEM VALUE VALUES (9);", "x", "x", ["9"])
        check("INSERT INTO t (x) VALUES (q'[it's, ; fine]');", "x", "x", ["q'[it's, ; fine]'"])
        if failures > 0 { print(failures, "failures"); exit(1) }
        print("SQL plugin parity and dialect tests passed")
    }
}
