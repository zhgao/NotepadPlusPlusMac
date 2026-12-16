import AppKit

@main struct LargeTypingTests {
    static func main() {
        _ = NSApplication.shared
        let app = App()
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 500),
                              styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs
        app.newDocument(nil)
        let editor = app.editors[0], doc = app.documents[0]
        let layout = editor.layoutManager!
        func colored() -> Bool {
            layout.temporaryAttribute(.foregroundColor, atCharacterIndex: 0, effectiveRange: nil) != nil
        }
        func waitFor(_ condition: () -> Bool) {
            let deadline = Date().addingTimeInterval(8)
            while !condition() && Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            }
            precondition(condition())
        }
        doc.language = .sql
        editor.string = "SELECT 1;"
        app.scheduleSyntax(editor: editor, document: doc)
        waitFor { colored() }
        // Grow beyond the syntax limit while preserving the colored prefix.
        let rows = String(repeating: "SELECT '中文🙂', 123 FROM t;\r\n", count: 80000)
        editor.insertText(rows, replacementRange: NSRange(location: 9, length: 0))
        precondition(!colored() && layout.allowsNonContiguousLayout)
        editor.setSelectedRange(NSRange(location: 4, length: 0))
        for _ in 0..<30 { editor.insertText("a", replacementRange: editor.selectedRange()) }
        precondition(editor.selectedRange() == NSRange(location: 34, length: 0))
        waitFor { doc.metrics != nil }
        precondition(doc.metrics?.starts.count == 80001 && doc.metrics?.length == rows.utf16.count + 39)
        precondition(!colored() && app.status.stringValue.contains("列：35"))
        editor.insertText("SELECT 1;", replacementRange: NSRange(location: 0, length: editor.textStorage!.length))
        waitFor { colored() && doc.metrics?.length == 9 }
        precondition(!layout.allowsNonContiguousLayout)
        doc.language = .plain
        app.scheduleSyntax(editor: editor, document: doc)
        precondition(!colored())
    }
}
