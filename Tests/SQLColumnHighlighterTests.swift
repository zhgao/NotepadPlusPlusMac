import Foundation

@main struct Tests {
    static func main() {
        let sql = "-- 中文; ignored\nINSERT INTO users (id, `name`, email) VALUES (1, '张,三', UPPER('a,b')), (2, '李''四', 'x');"
        let ns = sql as NSString
        func check(_ needle: String, column: String, values: [String], allowValue: Bool) {
            let pos = ns.range(of: needle).location
            guard pos != NSNotFound, let match = SQLColumnHighlighter.match(sql, position: pos, allowValue: allowValue) else { fatalError("No match for \(needle)") }
            precondition(ns.substring(with: match.column) == column)
            precondition(match.values.map { ns.substring(with: $0) } == values)
        }
        check("`name`", column: "`name`", values: ["'张,三'", "'李''四'"], allowValue: false)
        check("张,三", column: "`name`", values: ["'张,三'"], allowValue: true)
        check("email", column: "email", values: ["UPPER('a,b')", "'x'"], allowValue: false)
        precondition(SQLColumnHighlighter.match(sql, position: ns.range(of: "张,三").location, allowValue: false) == nil)
        precondition(SQLColumnHighlighter.match("SELECT 1;", position: 1, allowValue: true) == nil)
        print("SQL column highlighting tests passed")
    }
}
