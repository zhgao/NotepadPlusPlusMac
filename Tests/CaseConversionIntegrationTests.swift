import AppKit
@main struct Tests {
    static func wait(_ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(8)
        while !condition() && Date() < deadline { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
        precondition(condition(), "Case conversion did not complete")
    }
    static func drain() { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.06)) }
    static func main() {
        let application = NSApplication.shared, oldDelegate = NSApplication.shared.delegate, oldMenu = NSApplication.shared.mainMenu
        let suite = "CaseConversion." + UUID().uuidString, defaults: UserDefaults
        defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite); application.delegate = oldDelegate; application.mainMenu = oldMenu }
        let app = App(viewPreferences: defaults); app.indentationDefaults = defaults
        app.indentationSettings = IndentationSettings(width: 4, useSpaces: true)
        application.delegate = app
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs; app.newDocument(nil); app.makeMenu()
        let editor = app.editors[0] as! SQLTextView
        app.window.makeKeyAndOrderFront(nil); app.window.makeFirstResponder(editor)
        let menu = application.mainMenu!.items.compactMap(\.submenu).first { $0.title == "编辑" }!.items.compactMap(\.submenu).first { $0.title == "转换大小写" }!
        precondition(menu.items.count == 8)
        let proper = menu.items.first { $0.tag == CaseConversion.Mode.proper.rawValue }!
        editor.string = "isCharAlpha NMumericW"; editor.selectAll(nil)
        precondition(app.validateMenuItem(proper) && application.sendAction(proper.action!, to: nil, from: proper))
        precondition(editor.string == "Ischaralpha Nmumericw" && editor.selectedRange().length == 21)
        drain(); app.undoEditing(nil); precondition(editor.string == "isCharAlpha NMumericW")
        editor.undoManager!.removeAllActions(); editor.string = "straße\nstraße"
        let ranges = [MultiSelection.Selection(NSRange(location: 0, length: 6)), .init(NSRange(location: 7, length: 6))]
        editor.setEditingSelections(ranges); app.documents[0].bookmarks.toggle(1)
        let marks = app.documents[0].bookmarks.positions
        app.uppercaseSelection(nil)
        precondition(editor.string == "STRASSE\nSTRASSE" && editor.multipleCopyText() == "STRASSE\nSTRASSE")
        precondition(editor.editingSelections.map(\.range) == [NSRange(location: 0, length: 7), NSRange(location: 8, length: 7)])
        drain(); app.undoEditing(nil)
        precondition(editor.string == "straße\nstraße" && editor.editingSelections == ranges && app.documents[0].bookmarks.positions == marks)
        app.redoEditing(nil); precondition(editor.string == "STRASSE\nSTRASSE" && editor.multipleSelections?.count == 2)
        app.lowercaseSelection(nil); precondition(editor.string == "strasse\nstrasse")
        editor.isEditable = false; app.applyCaseConversion(.invert)
        precondition(!app.validateMenuItem(proper) && editor.string == "strasse\nstrasse")
        editor.isEditable = true; editor.undoManager!.removeAllActions(); editor.string = "\tstraße\n\tmiXeD"
        editor.setEditingSelections(MultiSelection.rectangle(editor.string, firstLine: 0, lastLine: 1, columns: 2..<10, tabWidth: 4))
        let columnBefore = editor.editingSelections
        app.uppercaseSelection(nil); precondition(editor.string == "\tSTRASSE\n\tMIXED" && editor.editingSelections[0].columns == 2..<11)
        drain(); app.undoEditing(nil); precondition(editor.string == "\tstraße\n\tmiXeD" && editor.editingSelections == columnBefore)
        editor.undoManager!.removeAllActions(); editor.string = "123"; editor.selectAll(nil)
        app.applyCaseConversion(.uppercase); precondition(!editor.undoManager!.canUndo)
        editor.setSelectedRange(NSRange(location: 0, length: 0)); precondition(!app.validateMenuItem(proper))
        editor.undoManager!.removeAllActions(); editor.string = "aBcDeFgHiJ"; editor.selectAll(nil)
        app.applyCaseConversion(.random)
        let randomized = editor.string
        if randomized != "aBcDeFgHiJ" {
            drain(); app.undoEditing(nil); precondition(editor.string == "aBcDeFgHiJ")
            app.redoEditing(nil); precondition(editor.string == randomized, "Redo must replay the recorded random output")
        }
        editor.undoManager!.removeAllActions()
        // Large conversions run in the worker, with current document, revision and selections checked before applying.
        editor.string = String(repeating: "abc ", count: 70_000); editor.selectAll(nil)
        app.applyCaseConversion(.uppercase); precondition(app.pendingCaseConversion != nil)
        wait { app.pendingCaseConversion == nil }
        precondition(editor.string == String(repeating: "ABC ", count: 70_000))
        drain(); app.undoEditing(nil); precondition(editor.string == String(repeating: "abc ", count: 70_000))
        app.applyCaseConversion(.uppercase); editor.string = "new content"
        wait { app.pendingCaseConversion == nil }; precondition(editor.string == "new content")
        editor.string = String(repeating: "abc ", count: 70_000); editor.selectAll(nil)
        app.applyCaseConversion(.uppercase); editor.setSelectedRange(NSRange(location: 0, length: 3))
        wait { app.pendingCaseConversion == nil }; precondition(editor.string.hasPrefix("abc "))
        editor.selectAll(nil); app.applyCaseConversion(.uppercase)
        editor.setSelectedRange(NSRange(location: 0, length: 0)); app.applyCaseConversion(.lowercase)
        precondition(app.pendingCaseConversion == nil && !app.status.stringValue.contains("正在转换"))
        editor.selectAll(nil); app.applyCaseConversion(.uppercase); app.newDocument(nil)
        wait { app.pendingCaseConversion == nil }; precondition(editor.string.hasPrefix("abc ") && app.editors[1].string.isEmpty)
        print("Menu routing, selected text, Unicode multi-selection undo/redo, columns, bookmarks, readonly, large background work and stale-result guards passed")
    }
}
