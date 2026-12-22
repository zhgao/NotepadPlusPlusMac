import AppKit

@main struct Tests {
    static func wait(_ label: String, _ condition: () -> Bool) {
        let end = Date().addingTimeInterval(18)
        while !condition() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        precondition(condition(), label)
    }

    static func main() {
        _ = NSApplication.shared
        let suite = "LargeFold." + UUID().uuidString
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        let app = App(viewPreferences: prefs)
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 850, height: 440),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        app.window.contentView = app.tabs
        app.tabs.delegate = app
        app.newDocument(nil)
        let view = app.editors[0] as! SQLTextView, doc = app.documents[0]
        let layout = view.layoutManager!
        app.window.makeKeyAndOrderFront(nil)
        func load(_ text: String, _ language: SyntaxLanguage) {
            doc.language = language
            view.string = text
            view.setSelectedRange(NSRange(location: 0, length: 0))
            doc.metrics = TextMetrics(text)
            app.scheduleSyntax(editor: view, document: doc)
        }
        func fold(_ tag: Int) {
            let item = NSMenuItem()
            item.tag = tag
            app.changeFold(item)
        }
        let samples: [SyntaxLanguage: String] = [
            .sql: "DO $$\nBEGIN\n SELECT 'END';\nEND;\n$$;\nBEGIN\nGO\nEND;",
            .python: "def f():\n    if x:\n        print(f'{x}')\n    return x",
            .javascript: "if (x) {\n const t = `a\n${f(1)}`;\n}",
            .swift: "func f() {\n let s = \"}\"\n}",
            .json: "{\n \"key\": [\n \"}\"\n ]\n}",
            .cpp: "void f() {\n auto x = R\"(})\";\n}",
            .c: "void f() {\n /* } */ puts(\"}\");\n}",
            .java: "class C {\n String x = \"}\"; // }\n}",
            .go: "func f() {\n s := `}\n{`\n}"
        ]
        for (language, sample) in samples {
            func structure(_ foldOnly: Bool) -> [[Int]] {
                let tokens = SyntaxHighlighter.tokens(in: sample, language: language, foldOnly: foldOnly)
                let blocks = FoldBlock.parse(sample, language: language, tokens: tokens)
                return blocks.map { [$0.line, $0.last, $0.level, $0.hidden.lowerBound, $0.hidden.upperBound] }
            }
            let expected = structure(false)
            precondition(!expected.isEmpty && structure(true) == expected, language.rawValue)
        }
        let header = "BEGIN\r\n  IF ready THEN\r\n    SELECT 'END IF;';\r\n  END IF;\r\nEND;\r\n"
        let pad = String(repeating: "SELECT '🙂', 1 /* BEGIN */;\r\n", count: 20000)
        let tail = "GO 2\r\nBEGIN\r\nINSERT INTO t (id, label) VALUES (1, '中文甲'), (2, '中文乙');\r\nEND;\r\nSELECT 42;"
        let sql = header + pad + tail
        let ns = sql as NSString
        precondition(ns.length > 500_000)
        load(sql, .sql)
        wait("background SQL folding") { view.folding.blocks.count == 3 }
        precondition(layout.allowsNonContiguousLayout)
        wait("visible SQL coloring") { view.hasSyntaxColors && view.viewportSyntax != nil }
        precondition(view.folding.blocks[1]?.level == 2 && view.folding.blocks[20006]?.last == 20008)
        let after = ns.range(of: "SELECT 42").location
        func y(_ position: Int) -> CGFloat {
            layout.ensureLayout(forCharacterRange: NSRange(location: position, length: 1))
            return layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: position), effectiveRange: nil).minY
        }
        layout.ensureLayout(for: view.textContainer!)
        let before = y(after)
        let scroll = view.enclosingScrollView!, ruler = scroll.verticalRulerView as! LineRuler
        func rulerY(_ position: Int) -> CGFloat {
            y(position) + view.textContainerOrigin.y - scroll.contentView.bounds.origin.y + 6
        }
        let point = ruler.convert(NSPoint(x: ruler.ruleThickness - 8, y: rulerY(0)), to: nil)
        let click = NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0,
            windowNumber: app.window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        ruler.mouseDown(with: click)
        precondition(view.folding.collapsed == [0] && doc.bookmarks.lines.isEmpty)
        precondition(ruler.line(at: rulerY(header.utf16.count)) == 5)
        let saved = view.captureViewport()!
        fold(-10)
        view.restoreViewport(saved, legacyY: nil, language: .sql)
        app.scheduleSyntax(editor: view, document: doc)
        wait("restore fold") { view.folding.collapsed == [0] }
        precondition(!layout.allowsNonContiguousLayout)
        fold(10)
        precondition(!layout.allowsNonContiguousLayout && view.folding.collapsed.count == 3)
        precondition(y(after) < before && !view.folding.hidden.contains(after))
        let column = ns.range(of: "label"), value = ns.range(of: "中文乙")
        view.setSelectedRange(NSRange(location: column.location, length: 0))
        precondition(view.folding.collapsed == [0, 1])
        app.highlightSQL(view, allowValue: false)
        func marked(_ point: Int) -> Bool {
            layout.temporaryAttribute(.backgroundColor, atCharacterIndex: point, effectiveRange: nil) != nil
        }
        wait("column to values") { marked(value.location) && marked(ns.range(of: "中文甲").location) }
        view.setSelectedRange(NSRange(location: value.location, length: 0))
        app.highlightSQL(view, allowValue: true)
        wait("reverse mapping") { marked(column.location) && !marked(ns.range(of: "中文甲").location) }
        fold(-10)
        precondition(view.folding.collapsed.isEmpty && layout.allowsNonContiguousLayout)
        layout.ensureLayout(for: view.textContainer!)
        precondition(abs(y(after) - before) < 1 && view.string == sql)
        precondition(view.selectedRange().location == value.location)

        let block = "func test() {\n  print(\"}\")\n}\n"
        let remainder = App.foldLimit - block.utf16.count
        let exact = block + String(repeating: String(repeating: " ", count: 99) + "\n", count: remainder / 100)
            + String(repeating: " ", count: remainder % 100)
        load(exact, .swift)
        wait("exact limit") { view.folding.blocks[0]?.last == 2 }
        wait("visible Swift coloring") { view.hasSyntaxColors && view.viewportSyntax != nil }
        load(exact + " ", .swift)
        precondition(view.folding.blocks.isEmpty && layout.allowsNonContiguousLayout && !view.hasSyntaxColors && view.viewportSyntax == nil)
        load(sql, .sql)
        let prior = doc.syntaxCancellation!
        load("SELECT 2;", .sql)
        precondition(prior.isCancelled)
        wait("syntax colors return") { view.hasSyntaxColors }
        precondition(view.folding.blocks.isEmpty && !layout.allowsNonContiguousLayout)
        load(sql, .sql)
        load(sql, .plain)
        RunLoop.main.run(until: Date().addingTimeInterval(0.45))
        precondition(view.folding.blocks.isEmpty && !view.hasSyntaxColors)
        print("Large SQL folds, layout, selection reveal, column highlights, cancellation and limits passed")
    }
}
