import AppKit

@main struct ViewportEndTests {
    static func main() {
        _ = NSApplication.shared
        let app = App()
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 650, height: 350),
                              styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs
        app.newDocument(nil)
        app.window.makeKeyAndOrderFront(nil)
        let view = app.editors[0] as! SQLTextView
        let layout = view.layoutManager!
        let row = "SELECT '中文🙂', 123 FROM t;\r\n"
        for count in [3, 400, 100_000] {
            for ending in ["", "\r\n"] {
                let body = String(repeating: row, count: count)
                view.string = body + "last" + ending
                view.setSelectedRange(NSRange(location: 0, length: 0))
                app.scheduleSyntax(editor: view, document: app.documents[0])
                let offset = body.utf16.count
                let target = SavedViewport(x: 0, character: offset, fraction: 0.25, folds: [])
                view.restoreViewport(target, legacyY: 1, language: .plain)
                app.window.displayIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.1))
                let glyph = layout.glyphIndexForCharacter(at: offset)
                let rect = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
                let y = rect.midY + view.textContainerOrigin.y
                precondition(view.visibleRect.minY <= y && y < view.visibleRect.maxY,
                             "Last line offscreen at \(count) rows: \(rect), \(view.visibleRect)")
                precondition(view.selectedRange().location == 0)
            }
        }
    }
}
