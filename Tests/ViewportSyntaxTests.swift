import AppKit

@main struct Tests {
    static func wait(_ label: String, _ condition: () -> Bool) {
        let end = Date().addingTimeInterval(18)
        while !condition() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        precondition(condition(), label)
    }

    static func main() {
        _ = NSApplication.shared
        let suite = "ViewportSyntax." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let app = App(viewPreferences: defaults)
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 850, height: 450),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        app.window.contentView = app.tabs
        app.tabs.delegate = app
        app.newDocument(nil)
        let view = app.editors[0] as! SQLTextView, doc = app.documents[0]
        let layout = view.layoutManager!
        app.window.makeKeyAndOrderFront(nil)
        func load(_ text: String) {
            doc.language = .sql
            view.string = text
            view.setSelectedRange(NSRange(location: 0, length: 0))
            view.scrollRangeToVisible(view.selectedRange())
            doc.metrics = TextMetrics(text)
            app.scheduleSyntax(editor: view, document: doc)
        }
        func color(_ offset: Int, _ attr: NSAttributedString.Key = .foregroundColor) -> NSColor? {
            layout.temporaryAttribute(attr, atCharacterIndex: offset, effectiveRange: nil) as? NSColor
        }
        func jump(_ index: Int) {
            view.setSelectedRange(NSRange(location: index, length: 0))
            view.scrollRangeToVisible(view.selectedRange())
        }
        let middle = String(repeating: "SELECT 'wrong', 999 FROM fake;\r\n", count: 18000)
        let sql = "SELECT 123, '🙂';\r\n/*\r\n" + middle + "*/\r\nINSERT INTO t (id, label) VALUES (7, '中文');"
        let ns = sql as NSString
        let column = ns.range(of: "label").location
        let value = ns.range(of: "中文").location
        let inside = ns.length / 2
        load(sql)
        wait("first viewport") { color(0) == .systemBlue }
        precondition(color(7) == .systemPurple)
        precondition(color(13) == .systemRed)
        jump(inside)
        wait("comment started thousands of lines above") { color(inside) == .systemGreen && color(0) == nil }
        jump(column)
        wait("scroll to SQL after comment") { color(value) == .systemRed && color(inside) == nil }
        app.highlightSQL(view, allowValue: false)
        wait("SQL background coexists with foreground") { color(value, .backgroundColor) != nil }
        precondition(color(value) == .systemRed && color(column, .backgroundColor) != nil)
        jump(0)
        wait("back to start") { color(0) == .systemBlue }
        view.setFolds([1])
        wait("fold changes visible ranges") { color(0) == .systemBlue && color(inside) == nil }
        view.setFolds([])
        wait("unfold keeps the visible viewport colored") { color(0) == .systemBlue }
        jump(value)
        wait("unfolded SQL value is colored when visible") { color(value) == .systemRed }
        view.insertText("-- ", replacementRange: NSRange(location: 0, length: 0))
        jump(3)
        wait("edit invalidation") { view.viewportSyntax?.visibleColor(at: 3) == .systemGreen }
        precondition(view.string == "-- " + sql)
        doc.language = .plain
        app.scheduleSyntax(editor: view, document: doc)
        precondition(color(3) == nil && view.viewportSyntax == nil)
        let line = "SELECT " + String(repeating: "1, ", count: 9000) + "'横向末尾';\n"
        let long = line + middle
        load(long)
        let right = (line as NSString).range(of: "横向末尾").location
        wait("horizontal start") { color(0) == .systemBlue }
        precondition(color(right) == nil)
        jump(right)
        wait("horizontal end") { color(right) == .systemRed && color(0) == nil }
        precondition(view.string == long && view.selectedRange().location == right)
        print("Visible SQL coloring, vertical and horizontal scroll, multiline comments, folds and edit invalidation passed")
    }
}
