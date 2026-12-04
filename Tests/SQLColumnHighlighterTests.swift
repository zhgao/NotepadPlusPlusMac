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
        let cr = "-- comment\rINSERT INTO t (id, label) VALUES (7, '中文');"
        let crText = cr as NSString
        guard let crHit = SQLColumnHighlighter.match(cr, position: crText.range(of: "label").location, allowValue: false) else { fatalError("CR-only comment prevented INSERT detection") }
        precondition(crHit.values.map { crText.substring(with: $0) } == ["'中文'"])
        let pg = "SELECT 1; INSERT INTO t (id, value) VALUES (1, $$x;y,z$$), (2, $tag$中文; x,y$tag$); SELECT 3;"
        let pgText = pg as NSString
        guard let pgHit = SQLColumnHighlighter.match(pg, position: pgText.range(of: "value").location, allowValue: false) else { fatalError("Dollar quoted value not found") }
        precondition(pgHit.values.map { pgText.substring(with: $0) } == ["$$x;y,z$$", "$tag$中文; x,y$tag$"])
        guard let pgReverse = SQLColumnHighlighter.match(pg, position: pgText.range(of: "中文").location, allowValue: true) else { fatalError("Dollar quoted reverse lookup failed") }
        precondition(pgText.substring(with: pgReverse.column) == "value" && pgReverse.values.count == 1)
        let unicode = "INSERT INTO t (a, 😀) VALUES (1, 😀);", unicodeText = unicode as NSString
        let emojiColumn = unicodeText.range(of: "😀").location
        guard let emojiHit = SQLColumnHighlighter.match(unicode, position: emojiColumn, allowValue: false) else { fatalError("Surrogate pair trimmed from column") }
        precondition(unicodeText.substring(with: emojiHit.column) == "😀" && unicodeText.substring(with: emojiHit.values[0]) == "😀")
        let noRows = "INSERT INTO t (id) VALUES" as NSString
        precondition(SQLColumnHighlighter.match(noRows as String, position: noRows.range(of: "id").location, allowValue: false) == nil)
        let placeholder = "INSERT INTO t (id, value) VALUES ($1, $2);" as NSString
        guard let placeholderHit = SQLColumnHighlighter.match(placeholder as String, position: placeholder.range(of: "value").location, allowValue: false) else { fatalError("Dollar parameter interpreted as quoted string") }
        precondition(placeholder.substring(with: placeholderHit.values[0]) == "$2")
        let tag = "$" + String(repeating: "a", count: 1024) + "$"
        let longValue = tag + String(repeating: "$" + String(repeating: "a", count: 128) + ";,", count: 50) + tag
        let adversarial = "INSERT INTO t (col) VALUES (\(longValue));" as NSString
        guard let longHit = SQLColumnHighlighter.match(adversarial as String, position: adversarial.range(of: "col").location, allowValue: false) else { fatalError("Long dollar tag failed") }
        precondition(adversarial.substring(with: longHit.values[0]) == longValue)
        print("SQL column highlighting tests passed")
    }
}
