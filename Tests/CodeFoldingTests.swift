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
        view.insertText("x", replacementRange: NSRange(location: 0, length: 0))
        precondition(view.folding.collapsed.isEmpty && view.string == "x" + source)
        print("Native layout, folding commands, navigation, editing and save passed")
    }
}
