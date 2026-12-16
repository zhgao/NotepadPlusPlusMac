import AppKit

@main struct Tests {
    static func main() throws {
        func blocks(_ text: String, _ language: SyntaxLanguage) -> [FoldBlock] {
            FoldBlock.parse(text, language: language, tokens: SyntaxHighlighter.tokens(in: text, language: language))
        }
        let source = "func f() {\r\n  if ok {\r\n    print(\"}中文\") // {\r\n  }\r\n}\r\nnext()"
        let tree = blocks(source, .swift)
        precondition(tree.map(\.level) == [1, 2] && tree.map(\.last) == [4, 3])
        precondition(blocks("def f():\n    if ok:\n        pass\n    return 2\nx=1", .python).map(\.last) == [3,2])
        precondition(blocks("BEGIN\n SELECT CASE\n WHEN x THEN 'END'\n END;\nEND;", .sql).map(\.level) == [1,2])
        precondition(blocks("{\n\"a\": [\n1\n]\n}", .json).map(\.level) == [1,2])
        precondition(blocks("// {\n\"}\"\n", .cpp).isEmpty)
        let sql = """
        BEGIN
          BEGIN /* tx */ TRANSACTION;
          IF ready THEN
            LOOP
              CASE x
                WHEN 1 THEN SELECT [END], 'END LOOP', @case;
              END /* nested /* END */ */ CASE;
            END LOOP;
          END IF;
          COMMIT;
        END;
        SELECT 42;
        """.replacingOccurrences(of: "\n", with: "\r\n")
        let foldedSQL = blocks(sql, .sql)
        precondition(foldedSQL.map(\.line) == [0, 2, 3, 4])
        precondition(foldedSQL.map(\.last) == [10, 8, 7, 6])
        precondition(foldedSQL.map(\.level) == [1, 2, 3, 4])
        precondition(blocks("begin try\nselect 1\nend try\nbegin catch\nthrow;\nend catch", .sql).map(\.last) == [2, 5])
        precondition(blocks("BEGIN\nCASE x\nWHEN 1 THEN 2\nEND\nCASE;\nEND;", .sql).map(\.last) == [5, 4])
        precondition(blocks("BEGIN\nSELECT (\nGO 2 -- batch\n)\nEND;", .sql).isEmpty)
        precondition(blocks("BEGIN\nSELECT go FROM t;\nEND;", .sql).map(\.last) == [2])
        for tx in [";", "TRAN t", "WORK", "IMMEDIATE", "DISTRIBUTED TRANSACTION"] {
            precondition(blocks("BEGIN \(tx)\nSELECT 1;\nEND;", .sql).isEmpty)
        }
        let routines = """
        BEGIN
          WHILE IF(active, 1, 0) > 0
          DO
            REPEAT
              IF (CASE WHEN x THEN 1 ELSE 0 END) = 1
              THEN
                SELECT IF(x, REPEAT('END IF', 3), '中文');
              ELSEIF y THEN
                IF z THEN
                  SELECT 2;
                END IF;
              END /* note */ IF;
            UNTIL done END REPEAT;
          END WHILE;
        END;
        SELECT 3;
        """
        let nested = blocks(routines, .sql)
        precondition(nested.map(\.line) == [0, 1, 3, 4, 8])
        precondition(nested.map(\.last) == [14, 13, 12, 11, 10])
        precondition(nested.map(\.level) == [1, 2, 3, 4, 5])
        precondition(blocks("WHILE x\nLOOP\n  NULL;\nEND LOOP;", .sql).map(\.line) == [0])
        precondition(blocks("BEGIN\nIF @x > 0\nBEGIN\nSELECT 1;\nEND;\nEND;", .sql).map(\.last) == [5, 4])
        precondition(blocks("BEGIN\nSELECT IF(a, b, c), REPEAT /* fn */ ('a', 2);\nEND;", .sql).map(\.last) == [2])
        precondition(blocks("IF x\nGO\nTHEN\nSELECT 1;\nEND IF;", .sql).isEmpty)
        precondition(blocks("IF x THEN\nSELECT 1;\nEND WHILE;", .sql).isEmpty)
        _ = NSApplication.shared
        let app = App()
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 320), styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs
        app.newDocument(nil)
        let view = app.editors[0] as! SQLTextView, doc = app.documents[0]
        view.string = source
        doc.language = .swift
        app.scheduleSyntax(editor: view, document: doc)
        let deadline = Date().addingTimeInterval(4)
        while view.folding.blocks.isEmpty && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
        precondition(view.folding.blocks.count == 2)
        let menu = NSMenu()
        app.addFoldCommands(menu)
        let items = menu.items.flatMap { $0.submenu?.items ?? [$0] }
        func execute(_ tag: Int) {
            let item = items.first { $0.tag == tag }!
            precondition(app.validateMenuItem(item) && NSApp.sendAction(item.action!, to: app, from: item))
        }
        let ns = source as NSString, inner = ns.range(of: "中文")
        let layout = view.layoutManager!, container = view.textContainer!
        func y(_ token: String) -> CGFloat {
            layout.ensureLayout(for: container)
            let glyph = layout.glyphIndexForCharacter(at: ns.range(of: token).location)
            return layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY
        }
        app.window.makeKeyAndOrderFront(nil)
        let original = y("next")
        let ruler = view.enclosingScrollView!.verticalRulerView as! LineRuler
        let offset = view.textContainerOrigin.y - view.enclosingScrollView!.contentView.bounds.origin.y
        let point = ruler.convert(NSPoint(x: ruler.ruleThickness - 8, y: y("func") + offset + 6), to: nil)
        let click = NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0,
                                       windowNumber: app.window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        ruler.mouseDown(with: click)
        precondition(view.folding.collapsed == [0] && doc.bookmarks.lines.isEmpty)
        precondition(ruler.line(at: y("next") + offset + 6) == 5)
        ruler.mouseDown(with: click)
        precondition(view.folding.collapsed.isEmpty && y("next") == original)
        view.setSelectedRange(inner)
        view.undoManager?.removeAllActions()
        doc.dirty = false
        view.isEditable = false
        execute(2)
        let partial = y("next")
        precondition(partial < original && view.folding.collapsed == [1])
        execute(10)
        precondition(y("next") < partial && view.folding.collapsed == [0,1])
        execute(-1)
        precondition(y("next") == partial && view.folding.collapsed == [1])
        execute(-10)
        precondition(y("next") == original)
        view.setSelectedRange(inner)
        execute(9)
        precondition(view.folding.collapsed == [1])
        execute(-9)
        precondition(view.folding.collapsed.isEmpty)
        execute(10)
        precondition(!doc.dirty && !view.undoManager!.canUndo && view.string == source)
        view.setSelectedRange(inner)
        precondition(view.folding.collapsed.isEmpty && y("next") == original)
        view.isEditable = true
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        doc.url = path
        execute(10)
        precondition(app.save(0, forcePanel: false))
        let saved = try Data(contentsOf: path)
        precondition(saved == Data(source.utf8))
        func settle() {
            RunLoop.current.run(until: Date().addingTimeInterval(0.35))
        }
        let prefix = "// 中文😀\r\n"
        view.setSelectedRange(NSRange(location: 0, length: 0))
        view.insertText(prefix, replacementRange: view.selectedRange())
        precondition(view.folding.collapsed == [1, 2] && view.string == prefix + source)
        settle()
        precondition(view.folding.collapsed == [1, 2])
        precondition(view.folding.blocks[1]?.start == prefix.utf16.count)
        view.undoManager!.undo()
        settle()
        precondition(view.string == source && view.folding.collapsed == [0, 1])
        view.undoManager!.redo()
        settle()
        precondition(view.string == prefix + source && view.folding.collapsed == [1, 2])
        view.setSelectedRange(NSRange(location: view.string.utf16.count, length: 0))
        view.insertText(" // after", replacementRange: view.selectedRange())
        settle()
        precondition(view.folding.collapsed == [1, 2])
        view.setSelectedRange((view.string as NSString).range(of: "中文", options: .backwards))
        precondition(view.folding.collapsed.isEmpty)
        execute(10)
        doc.language = .plain
        app.scheduleSyntax(editor: view, document: doc)
        precondition(view.folding.collapsed.isEmpty && view.folding.hidden.isEmpty)
        doc.language = .swift
        view.string = source
        app.scheduleSyntax(editor: view, document: doc)
        settle()
        execute(10)
        view.insertText("x", replacementRange: NSRange(location: 0, length: 0))
        settle()
        precondition(view.folding.collapsed == [1] && view.string == "x" + source)
        // Identical blocks cannot be distinguished by header text alone.
        let repeated = "if ok {\n    call()\n}\n"
        view.string = repeated + repeated
        app.scheduleSyntax(editor: view, document: doc)
        settle()
        view.setFolds([0])
        view.insertText("", replacementRange: NSRange(location: 0, length: repeated.utf16.count))
        settle()
        precondition(view.string == repeated && view.folding.collapsed.isEmpty && view.folding.hidden.isEmpty)
        view.string = repeated + repeated
        app.scheduleSyntax(editor: view, document: doc)
        settle()
        view.setFolds([3])
        view.insertText("", replacementRange: NSRange(location: 0, length: repeated.utf16.count))
        settle()
        precondition(view.string == repeated && view.folding.collapsed == [0])
        // A new comment delimiter can change syntax far beyond the edited range.
        view.insertText("/*\n", replacementRange: NSRange(location: 0, length: 0))
        settle()
        precondition(view.folding.collapsed.isEmpty && view.folding.hidden.isEmpty)
        doc.language = .sql
        view.string = sql
        app.scheduleSyntax(editor: view, document: doc)
        settle()
        view.setSelectedRange(NSRange(location: 0, length: 0))
        execute(10)
        precondition(view.folding.collapsed == [0, 2, 3, 4])
        precondition(view.folding.hidden.contains((sql as NSString).range(of: "COMMIT").location))
        precondition(!view.folding.hidden.contains((sql as NSString).range(of: "SELECT 42").location))
        precondition(view.string == sql)
        print("Native layout, folding commands, navigation, editing and save passed")
    }
}
