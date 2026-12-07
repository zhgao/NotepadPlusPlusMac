import AppKit
@main struct Tests {
    static func drain() { let end = Date().addingTimeInterval(0.05); while Date() < end { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) } }
    static func main() {
        _ = NSApplication.shared
        let name = "MultiSelectionIntegrationTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let app = App(viewPreferences: defaults)
        app.indentationDefaults = defaults
        app.indentationSettings = IndentationSettings(width: 4, useSpaces: true)
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs; app.newDocument(nil)
        let editor = app.editors[0] as! SQLTextView
        editor.string = "red one red two"
        let selections = [MultiSelection.Selection(NSRange(location: 0, length: 3)), .init(NSRange(location: 8, length: 3))]
        editor.setEditingSelections(selections)
        editor.insertText("blue", replacementRange: NSRange(location: NSNotFound, length: 0))
        precondition(editor.string == "blue one blue two" && editor.multipleSelections?.count == 2)
        drain(); editor.undoManager!.undo()
        precondition(editor.string == "red one red two" && editor.multipleSelections == selections)
        editor.undoManager!.redo()
        precondition(editor.string == "blue one blue two" && editor.multipleSelections?.count == 2)
        editor.insertText("!", replacementRange: NSRange(location: NSNotFound, length: 0))
        precondition(editor.string == "blue! one blue! two")
        editor.deleteBackward(nil)
        precondition(editor.string == "blue one blue two")
        editor.isEditable = false
        editor.insertText("blocked", replacementRange: NSRange(location: NSNotFound, length: 0)); editor.deleteForward(nil)
        precondition(editor.string == "blue one blue two")
        editor.isEditable = true; editor.undoManager!.removeAllActions()
        editor.string = "a\nb"
        editor.setEditingSelections(MultiSelection.rectangle(editor.string, firstLine: 0, lastLine: 1, columns: 4..<4, tabWidth: 4))
        editor.insertText("X", replacementRange: NSRange(location: NSNotFound, length: 0))
        precondition(editor.string == "a   X\nb   X")
        editor.pasteMultipleText("1\n2")
        precondition(editor.string == "a   X1\nb   X2")
        editor.undoManager!.removeAllActions(); editor.string = "  x\n  y"
        editor.setEditingSelections([.init(NSRange(location: 3, length: 0)), .init(NSRange(location: 7, length: 0))])
        app.documents[0].bookmarks.toggle(1)
        let oldMarks = app.documents[0].bookmarks.positions
        editor.insertNewline(nil)
        precondition(editor.string == "  x\n  \n  y\n  " && app.documents[0].bookmarks.lines == [2])
        drain(); editor.undoManager!.undo()
        precondition(editor.string == "  x\n  y" && app.documents[0].bookmarks.positions == oldMarks && editor.multipleSelections?.count == 2)
        editor.undoManager!.redo()
        precondition(editor.string == "  x\n  \n  y\n  " && app.documents[0].bookmarks.lines == [2])
        app.documents[0].bookmarks.toggle(0)
        editor.undoManager!.undo()
        precondition(editor.string == "  x\n  y" && app.documents[0].bookmarks.lines == [0, 1])
        editor.undoManager!.redo()
        precondition(app.documents[0].bookmarks.lines == [0, 2])
        editor.undoManager!.removeAllActions(); app.documents[0].bookmarks.positions = [:]
        editor.string = "a\nbb"
        editor.setEditingSelections([.init(NSRange(location: 1, length: 0)), .init(NSRange(location: 4, length: 0))])
        editor.insertTab(nil)
        precondition(editor.string == "a   \nbb  " && editor.multipleSelections?.count == 2)
        editor.undoManager!.removeAllActions(); editor.string = "red\nred"
        editor.setEditingSelections([.init(NSRange(location: 0, length: 3)), .init(NSRange(location: 4, length: 3))])
        editor.insertTab(nil)
        precondition(editor.string == "    red\n    red")
        editor.insertBacktab(nil)
        precondition(editor.string == "red\nred" && editor.multipleSelections?.count == 2)
        editor.undoManager!.removeAllActions(); editor.string = "abc\ndef"
        editor.setSelectedRange(NSRange(location: 1, length: 0)); app.toggleColumnSelection(nil)
        editor.setSelectedRange(NSRange(location: 6, length: 0)); app.toggleColumnSelection(nil)
        precondition(editor.multipleSelections?.count == 2 && editor.multipleCopyText() == "b\ne")
        editor.insertText("X", replacementRange: NSRange(location: NSNotFound, length: 0))
        precondition(editor.string == "aXc\ndXf")
        editor.undoManager!.removeAllActions(); editor.string = "id id id"
        editor.setSelectedRange(NSRange(location: 0, length: 2)); app.selectAllOccurrences(nil)
        precondition(editor.multipleSelections?.count == 3 && editor.multipleCopyText() == "id\nid\nid")
        let original = editor.string; app.deleteLines(nil)
        precondition(editor.string == original)
        editor.cancelOperation(nil)
        precondition(editor.multipleSelections == nil)
        print("Multi-caret input, independent undo state, readonly, virtual column insertion, distributed paste, newline bookmarks and occurrence selection passed")
    }
}
