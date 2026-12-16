import AppKit

@main struct DistantNavigationTests {
    static func main() {
        _ = NSApplication.shared
        let app = App()
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 360),
                              styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs
        app.newDocument(nil)
        let view = app.editors[0], doc = app.documents[0], scroll = view.enclosingScrollView!
        let ruler = scroll.verticalRulerView as! LineRuler
        let layout = view.layoutManager!
        let text = String(repeating: "SELECT '示例😀', 12345;\r\n", count: 30000)
        let metrics = TextMetrics(text)
        view.string = text
        doc.metrics = metrics
        app.scheduleSyntax(editor: view, document: doc)
        app.updateRuler(editor: view, document: doc)
        app.window.makeKeyAndOrderFront(nil)
        precondition(layout.allowsNonContiguousLayout)
        func jump(_ offset: Int, _ row: Int) {
            let range = NSRange(location: offset, length: 0)
            view.setSelectedRange(range)
            view.scrollRangeToVisible(range)
            app.window.displayIfNeeded()
            let fragment: NSRect
            if offset == view.textStorage!.length {
                fragment = layout.extraLineFragmentRect
            } else {
                fragment = layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: offset), effectiveRange: nil)
            }
            let y = fragment.midY + view.textContainerOrigin.y - scroll.contentView.bounds.origin.y
            precondition(fragment.height > 0 && y >= 0 && y < scroll.contentSize.height, "offscreen row \(row) at \(y)")
            precondition(ruler.line(at: y) == row, "wrong row \(row) at \(y)")
            precondition(view.selectedRange() == range)
        }
        // No full ensureLayout before the first jump.
        jump(metrics.starts[29000], 29000)
        jump(metrics.length, 30000)
        jump(metrics.starts[500], 500)
        view.insertText("头\n", replacementRange: NSRange(location: 0, length: 0))
        jump(metrics.starts[29000] + 2, 29001)
        app.wrapsLines = true
        app.applyWrap(to: view)
        precondition(!layout.allowsNonContiguousLayout)
        jump(metrics.starts[12000] + 2, 12001)
        app.wrapsLines = false
        app.applyWrap(to: view)
        precondition(layout.allowsNonContiguousLayout)
        jump(metrics.starts[22000] + 2, 22001)
        let insert = "INSERT INTO t (id, name) VALUES (7, '中文🙂');"
        let end = view.textStorage!.length
        view.insertText(insert, replacementRange: NSRange(location: end, length: 0))
        let column = end + (insert as NSString).range(of: "name").location
        let value = end + (insert as NSString).range(of: "中文").location
        jump(column, 30001)
        app.highlightSQL(view, allowValue: false)
        let deadline = Date().addingTimeInterval(5)
        func marked(_ i: Int) -> Bool {
            layout.temporaryAttribute(.backgroundColor, atCharacterIndex: i, effectiveRange: nil) != nil
        }
        while !marked(value) && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        precondition(marked(column) && marked(value))
        jump(0, 0)
        precondition(!marked(value))
    }
}
