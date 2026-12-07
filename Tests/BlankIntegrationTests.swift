import AppKit
@main struct Tests {
    static func wait(_ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(5)
        while !condition() && Date() < deadline { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
        precondition(condition(), "Blank operation did not complete")
    }
    static func main() {
        let application = NSApplication.shared, app = App()
        let oldDelegate = application.delegate, oldMenu = application.mainMenu
        application.delegate = app
        defer { application.delegate = oldDelegate; application.mainMenu = oldMenu }
        let name = "BlankIntegrationTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        app.indentationDefaults = defaults
        app.indentationSettings = IndentationSettings(width: 8)
        IndentationSettings.setLanguageOverride(IndentationSettings(width: 3), language: SyntaxLanguage.sql.rawValue, defaults: defaults)
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        app.newDocument(nil)
        app.makeMenu()
        let editor = app.editors[0]
        app.window.contentView = editor
        app.window.makeKeyAndOrderFront(nil)
        app.window.makeFirstResponder(editor)
        app.documents[0].language = .sql
        let editMenu = application.mainMenu!.items.first { $0.submenu?.title == "编辑" }!.submenu!
        let blankMenu = editMenu.items.first { $0.submenu?.title == "空白处理" }!.submenu!
        precondition(blankMenu.items.count == 8)
        let item = blankMenu.items.first { $0.tag == BlankOperations.Operation.tabsToSpaces.rawValue }!
        editor.string = "\tx\t\r\n"
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        precondition(application.sendAction(item.action!, to: nil, from: item))
        wait { editor.string == "   x  \r\n" }
        _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        app.undoEditing(nil)
        precondition(editor.string == "\tx\t\r\n")
        app.redoEditing(nil)
        precondition(editor.string == "   x  \r\n")
        editor.string = "  x  \n  y  "
        editor.setSelectedRange(NSRange(location: 2, length: 1))
        app.applyBlankOperation(.trimBoth)
        wait { editor.string == "x\n  y  " }
        precondition(editor.selectedRange() == NSRange(location: 0, length: 1))
        editor.isEditable = false
        app.applyBlankOperation(.eolToSpace)
        precondition(!app.validateMenuItem(item) && editor.string == "x\n  y  ")
        editor.isEditable = true
        editor.string = "\tx"
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        app.applyBlankOperation(.tabsToSpaces)
        app.documents[0].language = .plain
        wait { !app.status.stringValue.contains("正在处理") }
        precondition(editor.string == "\tx", "Old language indentation was applied after language switch")
        print("Blank-operation menus, language settings, undo/redo, selection and read-only protection passed")
    }
}
