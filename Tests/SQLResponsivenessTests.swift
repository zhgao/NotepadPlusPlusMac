import AppKit

@main struct Tests {
    static func main() {
        let prefix = "INSERT INTO t (id, name) VALUES "
        let row = "(123, '张三😀')"
        let large = prefix + Array(repeating: row, count: 120_000).joined(separator: ",") + ";"
        let text = large as NSString
        let name = text.range(of: "name"), id = text.range(of: "id")
        precondition((1_500_000...2_000_000).contains(text.length))
        var probes = 0
        let cancelled = SQLColumnHighlighter.match(large, position: name.location, allowValue: false) {
            probes += 1
            return probes >= 5
        }
        precondition(cancelled == nil && probes == 5)
        let last = text.range(of: "'张三😀'", options: .backwards)
        let reverse = SQLColumnHighlighter.match(large, position: last.location + 1, allowValue: true)
        precondition(reverse?.column == name && reverse?.values == [last])
        let forward = SQLColumnHighlighter.match(large, position: id.location, allowValue: false)
        precondition(forward?.values.count == 120_000)
        precondition(forward?.values.last == text.range(of: "123", options: .backwards))

        _ = NSApplication.shared
        let app = App()
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 250),
                              styleMask: [.titled], backing: .buffered, defer: false)
        app.tabs.delegate = app
        app.newDocument(nil)
        let editor = app.editors[0]
        let sample = prefix + Array(repeating: row, count: 4096).joined(separator: ",") + ";"
        editor.string = sample
        let sampleText = sample as NSString
        let firstValue = sampleText.range(of: "张三")
        let lastValue = sampleText.range(of: "张三", options: .backwards)
        func marked(_ range: NSRange) -> Bool {
            editor.layoutManager?.temporaryAttribute(.backgroundColor, atCharacterIndex: range.location, effectiveRange: nil) != nil
        }
        func waitFor(_ condition: () -> Bool) {
            let deadline = Date().addingTimeInterval(5)
            while !condition() && Date() < deadline {
                _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.002))
            }
            precondition(condition())
        }
        func move(_ range: NSRange) {
            editor.setSelectedRange(NSRange(location: range.location, length: 0))
            app.highlightSQL(editor, allowValue: false)
        }
        for i in 0..<200 { move(i.isMultiple(of: 2) ? id : name) }
        waitFor { marked(firstValue) }
        precondition(marked(name) && !marked(id) && !marked(lastValue))
        move(id)
        waitFor { marked(sampleText.range(of: "123", options: .backwards)) }
        precondition(marked(id) && !marked(name) && !marked(firstValue) && !marked(lastValue))
        move(name)
        waitFor { marked(firstValue) }
        app.newDocument(nil)
        precondition(app.current == 1)
        RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        precondition(!marked(name) && !marked(lastValue))
        app.tabs.selectTabViewItem(at: 0)
        move(name)
        waitFor { marked(firstValue) }
        app.toggleSQLHighlight(nil)
        RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        precondition(!marked(name) && !marked(firstValue) && !marked(lastValue))
        app.toggleSQLHighlight(nil)
        waitFor { marked(firstValue) }
        editor.string = "SELECT 1;"
        app.textDidChange(Notification(name: NSText.didChangeNotification, object: editor))
        RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        precondition(editor.string == "SELECT 1;" && !marked(NSRange(location: 0, length: 1)))
        let adjacent = """
        WITH src AS (
          WITH seed AS (SELECT '🙂' AS note)
          INSERT INTO t (id, name) VALUES (1, '甲') RETURNING *
        )
        INSERT INTO u (id, name) VALUES (2, '乙')
        INSERT TOP (1) #v (id, name) VALUES (3, '丙')
        """ as NSString
        editor.string = adjacent as String
        app.textDidChange(Notification(name: NSText.didChangeNotification, object: editor))
        let inner = adjacent.range(of: "name"), final = adjacent.range(of: "name", options: .backwards)
        let a = adjacent.range(of: "甲"), b = adjacent.range(of: "乙"), c = adjacent.range(of: "丙")
        move(final)
        waitFor { marked(c) }
        precondition(marked(final) && !marked(inner) && !marked(a) && !marked(b))
        editor.setSelectedRange(NSRange(location: a.location, length: 0))
        app.highlightSQL(editor, allowValue: true)
        waitFor { marked(inner) }
        precondition(marked(a) && !marked(b) && !marked(c) && !marked(final))
        let procedure = """
        CREATE PROCEDURE save_log() LANGUAGE plpgsql AS $proc$
        BEGIN
          INSERT INTO log (id, body) VALUES (1, $$甲;乙$$), (2, '🙂');
        END;
        $proc$;
        INSERT INTO log (id, body) VALUES (3, '外');
        """ as NSString
        editor.string = procedure as String
        app.textDidChange(Notification(name: NSText.didChangeNotification, object: editor))
        let body = procedure.range(of: "body"), outside = procedure.range(of: "外")
        let literal = procedure.range(of: "甲"), emoji = procedure.range(of: "🙂")
        move(body)
        waitFor { marked(literal) && marked(emoji) }
        precondition(marked(body) && !marked(outside))
        editor.setSelectedRange(NSRange(location: literal.location, length: 0))
        app.highlightSQL(editor, allowValue: true)
        waitFor { marked(body) && !marked(emoji) }
        precondition(marked(literal) && !marked(outside))
        print("SQL cancellation, large statements, rapid selection and batch invalidation passed")
    }
}
