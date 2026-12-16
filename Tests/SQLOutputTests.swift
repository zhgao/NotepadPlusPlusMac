import Foundation

@main struct SQLOutputTests {
    static func main() {
        let sql = """
        SELECT '🙂;';
        INSERT INTO #orders ([id], [客户])
        OUTPUT INSERTED.[id], CONCAT(N'VALUES (a,b);', LOWER(INSERTED.[客户]))
            INTO @audit (logID, [VALUES])
        OUTPUT INSERTED.* /* VALUES(0, 0) */
        VALUES (10, N'张,三'), (11, CONCAT(N'李', N'🙂')), (12);
        SELECT 1;
        """
        let ns = sql as NSString
        func match(_ needle: String, reverse: Bool) -> SQLColumnHighlighter.Match? {
            let position = ns.range(of: needle).location
            precondition(position != NSNotFound)
            return SQLColumnHighlighter.match(sql, position: position, allowValue: reverse)
        }
        let column = ns.range(of: "[客户]")
        let first = ns.range(of: "N'张,三'"), second = ns.range(of: "CONCAT(N'李', N'🙂')")
        precondition(match("客户", reverse: false)?.values == [first, second])
        let reverse = match("李", reverse: true)
        precondition(reverse?.column == column && reverse?.values == [second])
        for token in ["INSERTED", "logID", "[VALUES]", "VALUES (a,b)", "VALUES(0", "(12)", "SELECT 1"] {
            precondition(match(token, reverse: true) == nil, token)
        }

        func check(_ statement: String, _ expected: Bool, _ needle: String = "targetCol") {
            let text = statement as NSString
            let range = text.range(of: needle)
            precondition(range.location != NSNotFound)
            let hit = SQLColumnHighlighter.match(statement, position: range.location, allowValue: false)
            if expected {
                precondition(hit?.column == range && hit?.values == [text.range(of: "42", options: .backwards)], statement)
            } else { precondition(hit == nil, statement) }
        }
        let head = "INSERT INTO dbo.t (targetCol) "
        check(head + "oUtPuT inserted.* vAlUeS(42)", true)
        check(head + "OUTPUT inserted.c AS [values] INTO #log VALUES (42)", true)
        check(head + "OUTPUT @values, inserted.[VALUES] -- VALUES(9)\r\n VALUES (42)", true)
        check(head + "OUTPUT inserted.c INTO dbo.log ([copy]) VALUES (42)", true)
        check(head + "OUTPUT CASE WHEN inserted.c > 0 THEN 1 ELSE 0 END VALUES (42)", true)
        check("INSERT INTO t WITH (TABLOCK) (targetCol) OUTPUT inserted.* VALUES(42)", true)
        check(head + "OUTPUT inserted.* SELECT * FROM (VALUES (42)) AS x(n)", false)
        check(head + "OUTPUT inserted.* EXEC p @values = 42", false)
        check(head + "OUTPUT inserted.* DEFAULT VALUES", false)
        check(head + "OUTPUT inserted.* INSERT INTO u (other) VALUES (42)", false)
        check(head + "OUTPUT inserted.*\nGO\nINSERT INTO u (other) VALUES (42)", false)
        check(head + "OUTPUT VALUES (42)", false)
        check(head + "OUTPUT inserted.* INTO VALUES (42)", false)
        check(head + "OUTPUT inserted.* OUTPUT inserted.id VALUES (42)", false)
        check(head + "OUTPUT inserted.* INTO @dest OUTPUT inserted.id, inserted.x VALUES (42)", true)
        check("INSERT INTO output (targetCol) VALUES(42)", true)
        check(head + "OUTPUT f(1, 2 VALUES (42)", false)
        check(head + "OUTPUT inserted.* ) VALUES (42)", false)
        check(head + "OUTPUT inserted.* /* VALUES (42) */", false)
        check("INSERT INTO t OUTPUT inserted.id INTO @log (targetCol) VALUES (42)", false)
        check("INSERT INTO t WITH (targetCol) VALUES (42)", false)
        check("INSERT INTO t (targetCol) SELECT * FROM (VALUES(42)) v(c)", false)
        check("INSERT INTO [OUTPUT] (targetCol) VALUES(42)", true)
        check(head + "OVERRIDING USER VALUE VALUES (42)", true)
    }
}
