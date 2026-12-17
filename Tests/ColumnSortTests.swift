import AppKit

@main struct ColumnSortTests {
    static func main() throws {
        func sorted(_ source: String, _ columns: Range<Int>, _ mode: LineOrdering.SortMode,
                    descending: Bool = false) -> String {
            let rows = MultiSelection.rectangle(source, firstLine: 0, lastLine: TextMetrics(source).starts.count - 1,
                                                columns: columns, tabWidth: 4)
            guard let edit = try! LineOrdering.columnEdit(source, selections: rows, tabWidth: 4, mode: mode,
                                                          descending: descending, locale: Locale(identifier: "en_US")) else { return source }
            return (source as NSString).replacingCharacters(in: edit.plan.range, with: edit.plan.replacement)
        }
        precondition(sorted("Axx\nBxy\nCaa", 1..<2, .lexical) == "Caa\nAxx\nBxy")
        precondition(sorted("Aaa\nBxy\nCxx", 1..<2, .lexical, descending: true) == "Bxy\nCxx\nAaa")
        precondition(sorted("A10\nB2\nC1", 1..<1, .integer) == "C1\nB2\nA10")
        precondition(sorted("Ax\nBaa\nC", 1..<6, .length) == "C\nAx\nBaa")
        precondition(sorted("A9.2\nB3.5", 1..<4, .decimalDot) == "B3.5\nA9.2")
        precondition(sorted("A9,2\nB3,5", 1..<4, .decimalComma) == "B3,5\nA9,2")
        precondition(sorted("Az\nBb\nCa", 1..<2, .locale) == "Ca\nBb\nAz")
        precondition(sorted("AZ\nBa\nCA", 1..<2, .caseInsensitive) == "Ba\nCA\nAZ")
        precondition(sorted("中9\n🙂2\ne\u{301}a1", 2..<3, .integer) == "e\u{301}a1\n🙂2\n中9")
        precondition(sorted("abcZ\n\tX\na", 3..<4, .lexical) == "a\n\tX\nabcZ")
        precondition(sorted("A10\r\nB2\r\n", 1..<1, .integer) == "B2\r\nA10\r\n")
        let bad = "head\nA1\nB-\nC3"
        let badRows = MultiSelection.rectangle(bad, firstLine: 1, lastLine: 3, columns: 1..<2, tabWidth: 4)
        do {
            _ = try LineOrdering.columnEdit(bad, selections: badRows, tabWidth: 4, mode: .decimalDot, descending: false)
            preconditionFailure("invalid decimal")
        } catch let problem as LineOrdering.InvalidNumber { precondition(problem.line == 3) }
        let app = App(), application = NSApplication.shared
        let delegate = application.delegate, menu = application.mainMenu
        application.delegate = app
        defer { application.delegate = delegate; application.mainMenu = menu }
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 320),
                              styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs
        app.newDocument(nil)
        app.makeMenu()
        let editor = app.editors[0] as! SQLTextView, doc = app.documents[0]
        editor.textContainer?.widthTracksTextView = false
        app.window.makeKeyAndOrderFront(nil)
        app.window.makeFirstResponder(editor)
        let actions = application.mainMenu!.items.first { $0.submenu?.title == "编辑" }!.submenu!.items.first {
            $0.submenu?.title == "行操作"
        }!.submenu!
        let item = actions.items.first { $0.action == #selector(App.sortLines(_:)) && $0.tag == LineOrdering.SortMode.integer.rawValue * 2 }!
        let source = "head\r\nA:10\nB:2\rC:1\r\ntail"
        let expected = "head\r\nC:1\nB:2\rA:10\r\ntail"
        editor.string = source
        let selections = MultiSelection.rectangle(source, firstLine: 1, lastLine: 3, columns: 2..<4, tabWidth: 4)
        editor.setEditingSelections(selections)
        doc.bookmarks.add(lines: [0, 1, 4])
        let marks = doc.bookmarks.positions
        func wait() {
            let deadline = Date().addingTimeInterval(5)
            repeat { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            while app.status.stringValue.contains("正在处理") && Date() < deadline
            precondition(!app.status.stringValue.contains("正在处理"))
        }
        precondition(app.validateMenuItem(item))
        precondition(application.sendAction(item.action!, to: nil, from: item))
        wait()
        precondition(editor.string == expected && doc.bookmarks.lines == [0, 3, 4])
        precondition(editor.multipleCopyText() == "1 \n2 \n10")
        editor.undoManager!.undo()
        precondition(editor.string == source && editor.editingSelections == selections && doc.bookmarks.positions == marks)
        editor.undoManager!.redo()
        precondition(editor.string == expected && doc.bookmarks.lines == [0, 3, 4])
        editor.undoManager!.undo()
        app.sortLines(item)
        editor.setSelectedRange(NSRange(location: selections[0].range.location, length: 0))
        wait()
        precondition(editor.string == source && editor.multipleSelections == nil)
        editor.setEditingSelections(selections)
        editor.isEditable = false
        precondition(!app.validateMenuItem(item))
        editor.isEditable = true
        editor.setEditingSelections([.init(NSRange(location: 0, length: 0)), .init(NSRange(location: 3, length: 0))])
        precondition(!app.validateMenuItem(item))
    }
}
