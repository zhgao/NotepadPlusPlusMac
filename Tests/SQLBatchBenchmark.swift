import Foundation

@main struct Benchmark {
    static func main() {
        let unit = "WITH src AS (SELECT 1 AS n)\r\nINSERT TOP ((SELECT n FROM src)) #t (id, label) VALUES (1, N'🙂甲')\r\nGO 2 -- split\r\n"
        for level in [1000, 10000] {
            let nested = String(repeating: "WITH s AS (", count: level)
                + "INSERT INTO t (id, label) VALUES (1, N'🙂甲') RETURNING *"
                + String(repeating: ") SELECT * FROM s", count: level)
            measure("depth \(level)", nested)
        }
        let row = "INSERT INTO t (id, label) VALUES (1, N'🙂甲');\r\n"
        let routine = "CREATE PROCEDURE p() LANGUAGE plpgsql AS $body$\r\nBEGIN\r\n"
            + String(repeating: row, count: 41000) + "END;\r\n$body$;"
        measure("PL/pgSQL", routine)
        let mixed = "IF @ok = 1 BEGIN INSERT TOP (1) #t (id, label) VALUES (1, N'🙂甲') END ELSE PRINT 'skip' "
        let arm = "INTO t (id, label) VALUES (1, N'🙂甲')\r\n"
        measure("INSERT ALL", "INSERT ALL\r\n" + String(repeating: arm, count: 50000) + "SELECT 1 FROM dual")
        let partition = "INSERT IGNORE t PARTITION (p0) (id, label) VALUES ROW(1, N'🙂甲');\r\n"
        measure("PARTITION", String(repeating: partition, count: 29000))
        measure("mixed", String(repeating: mixed, count: 21000))
        measure("GO", String(repeating: unit, count: 16000))
        measure("adjacent", String(repeating: "INSERT TOP (1) #t (id, label) VALUES (1, N'🙂甲')\r\n", count: 36000))
    }

    static func measure(_ kind: String, _ sql: String) {
        let text = sql as NSString
        for option: NSString.CompareOptions in [[], .backwards] {
            let col = text.range(of: "label", options: option)
            let value = text.range(of: "N'🙂甲'", options: option)
            var times = [Double]()
            for _ in 0..<5 {
                let t = ProcessInfo.processInfo.systemUptime
                let hit = SQLColumnHighlighter.match(sql, position: col.location, allowValue: false)
                times.append((ProcessInfo.processInfo.systemUptime - t) * 1000)
                precondition(hit?.column == col && hit?.values == [value])
                let reverse = SQLColumnHighlighter.match(sql, position: value.location + 2, allowValue: true)
                precondition(reverse?.column == col && reverse?.values == [value])
            }
            print(kind, "length",text.length,"column",col.location,"median ms",times.sorted()[2])
        }
    }
}
