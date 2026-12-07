import AppKit
@main struct Tests {
    static func main() {
        let application = NSApplication.shared
        let app = App()
        let previousDelegate = application.delegate
        application.delegate = app
        defer { application.delegate = previousDelegate }
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        app.newDocument(nil)
        let editor = app.editors[0]
        app.window.contentView = editor
        app.window.makeKeyAndOrderFront(nil)
        app.window.makeFirstResponder(editor)
        app.documents[0].language = .sql
        editor.string = "SELECT x\r\nFROM t"
        editor.setSelectedRange(NSRange(location: 0, length: (editor.string as NSString).length))
        precondition(application.sendAction(#selector(App.toggleLineComment(_:)), to: nil, from: nil))
        precondition(editor.string == "-- SELECT x\r\n-- FROM t")
        _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        app.undoEditing(nil)
        precondition(editor.string == "SELECT x\r\nFROM t")
        editor.setSelectedRange(NSRange(location: 7, length: 1))
        app.addBlockComment(nil)
        precondition(editor.string == "SELECT /*x*/\r\nFROM t" && editor.selectedRange() == NSRange(location: 9, length: 1))
        app.removeBlockComment(nil)
        let deadline = Date().addingTimeInterval(3)
        while editor.string != "SELECT x\r\nFROM t" && Date() < deadline {
            _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
        precondition(editor.string == "SELECT x\r\nFROM t" && editor.selectedRange() == NSRange(location: 7, length: 1))
        editor.string = "/* preserve */"
        editor.setSelectedRange(NSRange(location: 5, length: 0))
        app.removeBlockComment(nil)
        editor.string = "new content"
        _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.1))
        precondition(editor.string == "new content", "Stale comment result overwrote newer text")
        editor.string = "SELECT x\r\nFROM t"
        editor.setSelectedRange(NSRange(location: 7, length: 1))
        editor.isEditable = false
        app.toggleLineComment(nil)
        app.addBlockComment(nil)
        app.removeBlockComment(nil)
        precondition(editor.string == "SELECT x\r\nFROM t")
        let menu = NSMenuItem(title: "comment", action: #selector(App.toggleLineComment(_:)), keyEquivalent: "")
        precondition(!app.validateMenuItem(menu))
        editor.isEditable = true
        app.documents[0].language = .json
        precondition(!app.validateMenuItem(menu))
        print("Comment actions, native undo, asynchronous removal and read-only protection passed")
    }
}
