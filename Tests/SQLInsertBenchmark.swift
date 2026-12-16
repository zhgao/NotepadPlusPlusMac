import Foundation

@main struct SQLInsertBenchmark {
    static func main() {
        let prefix = "INSERT TOP (COALESCE(@limit, 2)) PERCENT #t (id, label) OUTPUT INSERTED.id, CONCAT(N'VALUES(0)', INSERTED.label) INTO @audit (rowID, name) OUTPUT INSERTED.* VALUES "
        let row = "(1, N'张三😀')"
        let sql = prefix + Array(repeating: row, count: 120000).joined(separator: ",") + ";"
        let ns = sql as NSString
        let col = ns.range(of: "label"), last = ns.range(of: "N'张三😀'", options: .backwards)
        for reverse in [false,true] {
            var times = [Double]()
            for _ in 0..<5 {
                let start = ProcessInfo.processInfo.systemUptime
                let hit = SQLColumnHighlighter.match(sql, position: reverse ? last.location + 2 : col.location, allowValue: reverse)
                times.append((ProcessInfo.processInfo.systemUptime - start) * 1000)
                precondition(hit?.column == col && hit?.values.last == last && hit?.values.count == (reverse ? 1 : 120000))
            }
            print("units", ns.length, "reverse",reverse,"median ms", times.sorted()[2])
        }
    }
}
