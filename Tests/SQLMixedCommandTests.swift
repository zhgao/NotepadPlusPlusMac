import Foundation

@main struct SQLMixedCommandTests {
    static func main() {
        let first = "INSERT INTO t (id, label) VALUES (0, N'旧🙂')"
        let next = "INSERT TOP (2) #t (id, label) OUTPUT INSERTED.id INTO @log (audit) VALUES (1,N'甲'),(2,N'乙')"
        func verify(_ sql: String, valid: Bool = true) {
            let text = sql as NSString
            let col = text.range(of: "label", options: .backwards)
            let values = ["N'甲'", "N'乙'"].map { text.range(of: $0) }
            let hit = SQLColumnHighlighter.match(sql, position: col.location, allowValue: false)
            precondition(valid ? hit?.column == col && hit?.values == values : hit == nil, sql)
            for value in values {
                let reverse = SQLColumnHighlighter.match(sql, position: value.location + 2, allowValue: true)
                precondition(valid ? reverse?.column == col && reverse?.values == [value] : reverse == nil, sql)
            }
            let old = text.range(of: "N'旧🙂'")
            if old.location != NSNotFound {
                let prior = SQLColumnHighlighter.match(sql, position: old.location + 2, allowValue: true)
                precondition(prior?.column == text.range(of: "label") && prior?.values == [old], sql)
            }
        }
        for prefix in ["IF @ready = 1 BEGIN ", "IF @ready = 1 ", "BEGIN TRY ", "BEGIN CATCH ",
                       "BEGIN TRANSACTION ", "PRINT N'准备🙂' ", "SET @n = 2 ", "SELECT 1 ",
                       "UPDATE t SET id = 8 ", "DELETE FROM t WHERE id = 8 ", "DECLARE @n int ",
                       "WITH s AS (SELECT 1 AS n) SELECT n FROM s "] {
            verify(prefix + next)
            verify(first + " " + prefix + "/* INSERT fake */ " + next + " END")
        }
        for modifier in ["LOW_PRIORITY IGNORE", "HIGH_PRIORITY", "DELAYED", "OR ABORT", "OR IGNORE",
                         "OR REPLACE", "OR FAIL", "OR ROLLBACK"] {
            verify(first + " PRINT 'ok' " + next.replacingOccurrences(of: "INSERT TOP (2)", with: "INSERT /*comment*/ " + modifier + " INTO"))
        }
        verify("IF @ready = 1 " + first + " ELSE " + next)
        verify(first + " PRINT 'done' INSERT INTO u (id, label) VALUES (1,N'甲'),(2,N'乙')")
        verify("BEGIN " + first + " END ELSE BEGIN " + next + " END")
        for prefix in ["SELECT dbo.", "SELECT @", "SELECT x", "SELECT dbo. /* gap */ ",
                       "SELECT (", "WITH s AS (SELECT 1 ", "please ", "SELECT 1 + "] {
            verify(prefix + next, valid: false)
            verify(prefix + next.replacingOccurrences(of: "INSERT TOP (2)", with: "INSERT INTO"), valid: false)
        }
    }
}
