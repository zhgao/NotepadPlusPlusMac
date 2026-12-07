import AppKit
@main struct Tests {
    static func drain() { let end = Date().addingTimeInterval(0.05); while Date() < end { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) } }
    static func main() {
        _ = NSApplication.shared
        let name = "MultiNavigation." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let app = App(viewPreferences: defaults); app.indentationDefaults = defaults
        app.indentationSettings = IndentationSettings(width: 4, useSpaces: true)
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs; app.newDocument(nil)
        let editor = app.editors[0] as! SQLTextView
        editor.string = "alpha one\nbeta two"
        let carets = [MultiSelection.Selection(NSRange(location: 5, length: 0)), .init(NSRange(location: 14, length: 0))]
        editor.setEditingSelections(carets)
        editor.moveWordLeft(nil)
        precondition(editor.editingSelections.map(\.range.location) == [0, 10])
        editor.moveWordRight(nil)
        precondition(editor.editingSelections.map(\.range.location) == [5, 14])
        editor.moveLeftAndModifySelection(nil)
        precondition(editor.multipleCopyText() == "a\na")
        editor.moveRightAndModifySelection(nil)
        precondition(editor.editingSelections.map(\.range) == carets.map(\.range))
        editor.deleteWordBackward(nil)
        precondition(editor.string == " one\n two")
        drain(); editor.undoManager!.undo()
        precondition(editor.string == "alpha one\nbeta two" && editor.multipleSelections?.count == 2)
        editor.undoManager!.redo()
        precondition(editor.string == " one\n two")
        editor.isEditable = false; editor.moveDown(nil); editor.deleteWordForward(nil)
        precondition(editor.string == " one\n two")
        editor.isEditable = true; editor.undoManager!.removeAllActions()
        editor.string = "\tx\n\ty"
        editor.setEditingSelections(MultiSelection.rectangle(editor.string, firstLine: 0, lastLine: 1, columns: 2..<3, tabWidth: 4))
        editor.insertText("A", replacementRange: NSRange(location: NSNotFound, length: 0))
        precondition(editor.string == "  A x\n  A y")
        drain(); app.setIndentationSettings(IndentationSettings(width: 2, useSpaces: true))
        editor.undoManager!.undo()
        precondition(editor.string == "\tx\n\ty" && editor.editingSelections.map(\.range) == [NSRange(location: 1, length: 1), NSRange(location: 4, length: 1)])
        editor.insertText("B", replacementRange: NSRange(location: NSNotFound, length: 0))
        precondition(editor.string == "\tB\n\tB", "Undo restored stale tab padding from the old indentation width")
        editor.undoManager!.removeAllActions(); editor.string = "\tx\n\ty"
        editor.setEditingSelections(MultiSelection.rectangle(editor.string, firstLine: 0, lastLine: 1, columns: 2..<3, tabWidth: 2))
        app.documents[0].language = .sql
        app.setLanguageIndentation(IndentationSettings(width: 8), for: .sql)
        precondition(editor.string == "\tx\n\ty" && editor.editingSelections[0].prefix == 2 && editor.editingSelections[0].suffix == 5)
        editor.insertText("C", replacementRange: NSRange(location: NSNotFound, length: 0))
        precondition(editor.string == "  C     x\n  C     y")
        print("Native word actions, Shift selections, readonly navigation, undo across width changes and language overrides passed")
    }
}
