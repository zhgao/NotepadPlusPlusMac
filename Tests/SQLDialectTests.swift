import Foundation

@main struct SQLDialectTests {
    static func main() {
        func check(_ sql: String, _ marker: String, _ expected: [String], last: Bool = false) {
            let text = sql as NSString
            let column = text.range(of: marker, options: last ? .backwards : [])
            precondition(column.location != NSNotFound)
            let values = expected.map { text.range(of: $0) }
            let found = SQLColumnHighlighter.match(sql, position: column.location, allowValue: false)
            if expected.isEmpty { precondition(found == nil, sql); return }
            precondition(found?.column == column && found?.values == values, sql)
            for value in values {
                precondition(value.location != NSNotFound)
                let reverse = SQLColumnHighlighter.match(sql, position: NSMaxRange(value) - 1, allowValue: true)
                precondition(reverse?.column == column && reverse?.values == [value], sql)
            }
        }
        func miss(_ sql: String, _ needle: String) {
            let point = (sql as NSString).range(of: needle).location
            precondition(point != NSNotFound)
            precondition(SQLColumnHighlighter.match(sql, position: point, allowValue: true) == nil, sql)
        }
        let arms = """
        INTO a (id, label) VALUES (x, q'[甲, INTO x (label) VALUES (0); 🙂]')
        /* INTO fake */ INTO b (label, id) VALUES (COALESCE(src, '乙'), x)
        """
        let all = "INSERT /*+ APPEND */ ALL " + arms + " SELECT x, src FROM data"
        check(all, "label", ["q'[甲, INTO x (label) VALUES (0); 🙂]'"])
        check(all, "label", ["COALESCE(src, '乙')"], last: true)
        miss(all, "fake")
        miss(all, "data")
        for mode in ["FIRST ", "ALL ", ""] {
            let conditional = """
            INSERT \(mode)WHEN CASE WHEN n > 2 THEN 1 ELSE 0 END = 1 THEN
            \(arms)
            WHEN EXISTS (SELECT 1 FROM s WHERE s.k = x) THEN
              INTO c PARTITION (p1) (id, cn) VALUES (x, '中文')
            ELSE INTO d (label, id) VALUES ('其他', x)
            SELECT x, src, n FROM data
            """
            check(conditional, "label", ["q'[甲, INTO x (label) VALUES (0); 🙂]'"])
            check(conditional, "cn", ["'中文'"])
            check(conditional, "label", ["'其他'"], last: true)
            miss(conditional, "n >")
            miss(conditional, "p1")
            miss(conditional, "s.k")
        }
        let malformed = "INSERT ALL INTO t (a,b) VALUES (42) INTO u (ok) VALUES (99) SELECT 1 FROM dual"
        check(malformed, "a,b", [])
        miss(malformed, "42")
        check(malformed, "ok", ["99"])
        for prefix in ["INSERT FIRST", "INSERT WHEN x", "INSERT ALL WHEN x THEN SELECT 1", "INSERT ALL SELECT 1"] {
            miss(prefix + " INTO t (bad) VALUES (4)", "bad")
        }
        for prefix in ["INSERT IGNORE t", "INSERT HIGH_PRIORITY IGNORE INTO db.t", "INSERT INTO t"] {
            let mysql = prefix + " PARTITION (p0, `p1`) (id, label) VALUES ROW(1,'甲'), rOw /* note */ (2, CONCAT('🙂', '乙')) ON DUPLICATE KEY UPDATE label2='no'"
            check(mysql, "label", ["'甲'", "CONCAT('🙂', '乙')"])
            miss(mysql, "p0")
            miss(mysql, "note")
            miss(mysql, "label2")
        }
        check("INSERT IGNORE t (name) VALUES (12), (15)", "name", ["12", "15"])
        for fragment in ["PARTITION ()", "PARTITION (p1,)", "PARTITION (p1 x)"] {
            miss("INSERT INTO t " + fragment + " (bad) VALUES (1)", "bad")
        }
        miss("INSERT INTO t (bad) VALUES ROWX(1)", "bad")
        miss("INSERT INTO t (bad) VALUES ROW(1), (22)", "22")
        let many = "INSERT ALL " + String(repeating: "INTO t (id) VALUES (x) ", count: 5000) + "INTO z (finalCol) VALUES (lastVal) SELECT * FROM s"
        check(many, "finalCol", ["lastVal"])
        print("Oracle multi-table arms and MySQL partitioned row constructors passed")
    }
}
