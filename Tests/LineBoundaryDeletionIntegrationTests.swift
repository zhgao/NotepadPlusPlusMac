import AppKit
@main struct Tests {
    static func drain() { let end = Date().addingTimeInterval(0.05); while Date() < end { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) } }
    static func main() {
        _ = NSApplication.shared
        // Compare the native policy against AppKit at every grapheme boundary, including EOL/EOF.
        for source in ["abc\ndef", "ab\r\ncd", "ab\rcd", "😀e\u{301}\tx\nq", "", "\n\n"] {
            let text = source as NSString
            var points = [0], cursor = 0
            while cursor < text.length { cursor = NSMaxRange(text.rangeOfComposedCharacterSequence(at: cursor)); points.append(cursor) }
            for point in points {
                for back in [true, false] {
                    let native = NSTextView(frame: NSRect(x: 0, y: 0, width: 800, height: 200))
                    native.string = source; native.setSelectedRange(NSRange(location: point, length: 0))
                    if back { native.deleteToBeginningOfLine(nil) } else { native.deleteToEndOfLine(nil) }
                    let plan = MultiSelection.deletingToLineBoundary(source, selections: [.init(NSRange(location: point, length: 0))], backwards: back, style: .macOS, tabWidth: 4)!
                    precondition(text.replacingCharacters(in: plan.range, with: plan.replacement) == native.string, "AppKit mismatch at \(point), backwards \(back), \(source.debugDescription)")
                }
            }
        }
        let suite = "LineBoundary." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let app = App(viewPreferences: defaults); app.indentationDefaults = defaults
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs; app.newDocument(nil); app.makeMenu()
        let editor = app.editors[0] as! SQLTextView
        editor.string = "abc\r\ndef\r\nghi"
        let carets = [MultiSelection.Selection(NSRange(location: 3, length: 0)), .init(NSRange(location: 8, length: 0))]
        editor.setEditingSelections(carets); app.documents[0].bookmarks.toggle(2)
        let marks = app.documents[0].bookmarks.positions
        editor.doCommand(by: #selector(NSTextView.deleteToEndOfParagraph(_:)))
        precondition(editor.string == "abcdefghi" && app.documents[0].bookmarks.lines == [0])
        drain(); editor.undoManager!.undo()
        precondition(editor.string == "abc\r\ndef\r\nghi" && editor.editingSelections == carets && app.documents[0].bookmarks.positions == marks)
        editor.undoManager!.redo(); precondition(editor.string == "abcdefghi")
        drain(); editor.undoManager!.undo(); editor.undoManager!.removeAllActions()
        app.deleteToLineEnd(nil)
        precondition(editor.string == "abc\r\ndef\r\nghi" && !editor.undoManager!.canUndo, "Windows EOL deletion must be a no-op")
        editor.setEditingSelections([.init(NSRange(location: 1, length: 0)), .init(NSRange(location: 6, length: 0))])
        let before = editor.editingSelections
        app.deleteToLineStart(nil); precondition(editor.string == "bc\r\nef\r\nghi")
        drain(); editor.undoManager!.undo()
        precondition(editor.string == "abc\r\ndef\r\nghi" && editor.editingSelections == before)
        editor.isEditable = false
        let item = NSMenuItem(title: "Delete", action: #selector(App.deleteToLineEnd(_:)), keyEquivalent: "")
        precondition(!app.validateMenuItem(item)); app.deleteToLineEnd(nil)
        editor.doCommand(by: #selector(NSTextView.deleteToBeginningOfParagraph(_:)))
        precondition(editor.string == "abc\r\ndef\r\nghi")
        editor.isEditable = true; editor.undoManager!.removeAllActions(); editor.string = "abcdef"
        editor.setSelectedRange(NSRange(location: 2, length: 2)); app.deleteToLineStart(nil)
        precondition(editor.string == "ef", "Windows deletion uses the active caret")
        drain(); editor.undoManager!.undo(); precondition(editor.string == "abcdef" && editor.selectedRange() == NSRange(location: 2, length: 2))
        let deletionMenu = NSApp.mainMenu!.items.compactMap(\.submenu).first(where: { $0.title == "编辑" })!.items.compactMap(\.submenu).first(where: { $0.title == "删除" })!
        precondition(deletionMenu.items.map(\.action).contains(#selector(App.deleteToLineStart(_:))) && deletionMenu.items.map(\.action).contains(#selector(App.deleteToLineEnd(_:))))
        print("Native AppKit differential checks, paragraph command routing, menu actions, CRLF joins, undo selections/bookmarks and readonly passed")
    }
}
