import AppKit
@main struct Tests {
    static func wait(_ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(5)
        while !condition() && Date() < deadline { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
        precondition(condition(), "Line operation did not complete")
    }
    static func main() {
        let application = NSApplication.shared, app = App()
        let oldDelegate = application.delegate, oldMenu = application.mainMenu
        application.delegate = app
        defer { application.delegate = oldDelegate; application.mainMenu = oldMenu }
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        app.newDocument(nil)
        app.makeMenu()
        let editor = app.editors[0]
        app.window.contentView = editor
        app.window.makeKeyAndOrderFront(nil)
        app.window.makeFirstResponder(editor)
        let menu = application.mainMenu!.items.first { $0.submenu?.title == "编辑" }!.submenu!.items.first { $0.submenu?.title == "行操作" }!.submenu!
        precondition(menu.items.filter { $0.action == #selector(App.sortLines(_:)) }.count == 14)
        let item = menu.items.first { $0.tag == LineOrdering.SortMode.integer.rawValue * 2 && $0.action == #selector(App.sortLines(_:)) }!
        editor.string = "value10\r\nvalue2\r\nvalue1"
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        precondition(application.sendAction(item.action!, to: nil, from: item))
        wait { editor.string == "value1\r\nvalue2\r\nvalue10" }
        _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        app.undoEditing(nil)
        precondition(editor.string == "value10\r\nvalue2\r\nvalue1")
        app.redoEditing(nil)
        precondition(editor.string == "value1\r\nvalue2\r\nvalue10")
        editor.string = "a\na\nb\na"
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        app.removeDuplicateLines(nil)
        wait { editor.string == "a\nb" }
        editor.isEditable = false
        app.reverseLineOrder(nil)
        precondition(!app.validateMenuItem(item) && editor.string == "a\nb")
        editor.isEditable = true
        editor.string = "b\na"
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        app.applyLineOrdering(.sort(.lexical, descending: false))
        editor.string = "new content"
        wait { !app.status.stringValue.contains("正在处理") }
        precondition(editor.string == "new content")
        editor.string = "2\n-\n1"
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        app.applyLineOrdering(.sort(.decimalDot, descending: false))
        wait { app.status.stringValue.contains("无法转换") }
        precondition(editor.string == "2\n-\n1")
        print("Sorting menu routing, background processing, undo/redo, duplicates, stale result and read-only checks passed")
    }
}
