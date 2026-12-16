import Foundation

@main struct SQLInsertHeaderTests {
    static func main() {
        func check(_ header: String, valid: Bool = true) {
            let sql = header + " (keyID, [标签]) OUTPUT INSERTED.keyID INTO @log (auditID) VALUES (1, N'甲'), (2, CONCAT(N'乙', N'🙂'));"
            let text = sql as NSString
            func hit(_ needle: String, reverse: Bool) -> SQLColumnHighlighter.Match? {
                let range = text.range(of: needle)
                precondition(range.location != NSNotFound)
                return SQLColumnHighlighter.match(sql, position: range.location, allowValue: reverse)
            }
            let forward = hit("标签", reverse: false), reverse = hit("乙", reverse: true)
            if valid {
                let col = text.range(of: "[标签]")
                let last = text.range(of: "CONCAT(N'乙', N'🙂')")
                precondition(forward?.column == col && forward?.values == [text.range(of: "N'甲'"), last], header)
                precondition(reverse?.column == col && reverse?.values == [last], header)
            } else {
                precondition(forward == nil && reverse == nil, header)
            }
            precondition(hit("auditID", reverse: true) == nil)
            if header.contains("@limit") { precondition(hit("@limit", reverse: true) == nil) }
        }
        for header in [
            "INSERT TOP (2) INTO dbo.t",
            "INSERT TOP (@limit) PERCENT dbo.t",
            "SELECT 1; /*🙂*/ iNsErT ToP (COALESCE(@limit, 2)) pErCeNt InTo [db].[dbo].[表]",
            "INSERT TOP (CAST(')' AS int)) /* comment */ @orders",
            "INSERT TOP (1 /* ) */ + (2)) #work",
            "INSERT TOP (10) PERCENT ##work WITH (TABLOCK)",
            "INSERT #t", "INSERT ##t", "INSERT @t", "INSERT dbo.t",
            "INSERT [db]..[Order Details]", "INSERT [表]", "INSERT 表",
            "INSERT /* INTO */ dbo.[target] WITH (TABLOCK)",
            "INSERT INTO t", "INSERT IGNORE INTO t", "INSERT OR REPLACE INTO t"
        ] { check(header) }
        for header in [
            "INSERT TOP () INTO t", "INSERT TOP (/*nothing*/) t", "INSERT TOP 1 INTO t",
            "INSERT TOP (1 INTO t", "INSERT TOP (1) PERCENT INTO", "INSERT TOP (1) INTO INTO t",
            "INSERT TOP (1) PERCENT PERCENT t", "INSERT SELECT", "INSERT INTO",
            "INSERT 'literal'", "INSERT dbo.", "INSERT @", "INSERT 3", "INSERT a b",
            "please INSERT t", "SELECT dbo.INSERT t", "SELECT @INSERT t", "REINSERT t",
            "SELECT INSERT(t, 1, 1, 'x')", "INSERT t OUTPUT INSERTED.id INTO @audit"
        ] { check(header, valid: false) }
        for source in ["INSERT INTO t AS alias (keyID) VALUES (42)",
                       "WITH c AS (SELECT 1) INSERT INTO t (keyID) VALUES (42)",
                       "INSERT TOP(1) #t (keyID) VALUES (42)"] {
            let text = source as NSString
            let result = SQLColumnHighlighter.match(source, position: text.range(of: "keyID").location, allowValue: false)
            precondition(result?.values == [text.range(of: "42")], source)
        }
        let missing = "INSERT TOP (2) dbo.t OUTPUT INSERTED.id INTO @log (auditID) VALUES (42)"
        precondition(SQLColumnHighlighter.match(missing, position: (missing as NSString).range(of: "auditID").location, allowValue: false) == nil)
    }
}
