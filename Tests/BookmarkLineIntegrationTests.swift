import AppKit
final class MemoryBookmarkClipboard: BookmarkClipboard {
    private(set) var changeCount = 0
    private var value: String?
    func readString() -> String? { value }
    func writeString(_ value: String) -> Bool { self.value = value; changeCount += 1; return true }
}
@main struct Tests {
    static func wait(_ condition: () -> Bool) { let deadline = Date().addingTimeInterval(8); while !condition() && Date() < deadline { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) }; precondition(condition()) }
    static func drain() { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.06)) }
    static func main() {
        let application = NSApplication.shared, oldDelegate = NSApplication.shared.delegate, oldMenu = NSApplication.shared.mainMenu
        let suite = "BookmarkLines." + UUID().uuidString, defaults: UserDefaults
        defaults = UserDefaults(suiteName: suite)!
        let board = MemoryBookmarkClipboard()
        defer { defaults.removePersistentDomain(forName: suite); application.delegate = oldDelegate; application.mainMenu = oldMenu }
        let app = App(viewPreferences: defaults); app.bookmarkPasteboard = board; application.delegate = app
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs; app.newDocument(nil); app.makeMenu(); app.window.makeKeyAndOrderFront(nil)
        let editor = app.editors[0] as! SQLTextView, doc = app.documents[0]
        app.window.makeFirstResponder(editor)
        editor.string = "a\nb\nc\nd"; doc.bookmarks.toggle(1); doc.bookmarks.toggle(3)
        let marks = doc.bookmarks.positions
        let selection = [MultiSelection.Selection(NSRange(location: 0, length: 1)), .init(NSRange(location: 4, length: 1))]
        editor.setEditingSelections(selection)
        let menu = NSApp.mainMenu!.items.compactMap(\.submenu).first { $0.title == "编辑" }!.items.compactMap(\.submenu).first { $0.title == "书签" }!
        let next = menu.items.first { $0.action == #selector(App.nextBookmark(_:)) }!
        precondition(next.keyEquivalent == String(UnicodeScalar(NSF2FunctionKey)!) && next.keyEquivalentModifierMask.isEmpty)
        let remove = menu.items.first { $0.action == #selector(App.removeBookmarkedLines(_:)) }!
        precondition(app.validateMenuItem(remove) && application.sendAction(remove.action!, to: nil, from: remove))
        precondition(editor.string == "a\nc\n" && doc.bookmarks.lines.isEmpty)
        doc.bookmarks.toggle(1); let laterID = doc.bookmarks.positions.keys.first!
        drain(); app.undoEditing(nil)
        precondition(editor.string == "a\nb\nc\nd" && editor.editingSelections == selection && doc.bookmarks.positions[laterID] == 2)
        for (id, line) in marks { precondition(doc.bookmarks.positions[id] == line) }
        app.redoEditing(nil); precondition(editor.string == "a\nc\n" && doc.bookmarks.positions == [laterID: 1])
        editor.undoManager!.removeAllActions(); editor.string = "a\r\nb\nc\rd"; doc.bookmarks.positions = [:]; doc.bookmarks.toggle(1); doc.bookmarks.toggle(3)
        let beforePaste = doc.bookmarks.positions
        board.writeString("X\nY")
        app.pasteBookmarkedLines(nil)
        precondition(editor.string == "a\r\nX\nY\nc\rX\nY" && doc.bookmarks.lines == [1, 4])
        drain()
        app.undoEditing(nil)
        guard editor.string == "a\r\nb\nc\rd" && doc.bookmarks.positions == beforePaste else {
            fatalError("Multiline bookmark paste undo did not restore its text and marks")
        }
        editor.undoManager!.removeAllActions(); editor.string = "a\n"; editor.setSelectedRange(NSRange(location: 0, length: 0)); doc.bookmarks.positions = [:]; doc.bookmarks.toggle(1); doc.dirty = false
        let emptyMark = doc.bookmarks.positions
        app.removeBookmarkedLines(nil); precondition(editor.string == "a\n" && doc.bookmarks.lines.isEmpty && !doc.dirty)
        drain(); app.undoEditing(nil); precondition(doc.bookmarks.positions == emptyMark && !doc.dirty)
        app.redoEditing(nil); precondition(doc.bookmarks.lines.isEmpty)
        editor.undoManager!.removeAllActions(); editor.string = "a\r\nb\nc"; doc.bookmarks.positions = [:]; doc.bookmarks.toggle(0); doc.bookmarks.toggle(2)
        app.copyBookmarkedLines(nil); precondition(board.readString() == "a\r\nc")
        app.cutBookmarkedLines(nil); precondition(editor.string == "b\n" && board.readString() == "a\r\nc" && doc.bookmarks.lines.isEmpty)
        drain(); app.undoEditing(nil); precondition(editor.string == "a\r\nb\nc" && doc.bookmarks.lines == [0, 2])
        editor.isEditable = false; let clipboardVersion = board.changeCount
        app.cutBookmarkedLines(nil); app.removeBookmarkedLines(nil); app.pasteBookmarkedLines(nil)
        precondition(editor.string == "a\r\nb\nc" && !app.validateMenuItem(remove) && board.changeCount == clipboardVersion)
        app.copyBookmarkedLines(nil); precondition(board.readString() == "a\r\nc")
        editor.isEditable = true; editor.undoManager!.removeAllActions(); doc.bookmarks.positions = [:]
        app.removeUnbookmarkedLines(nil); precondition(editor.string.isEmpty)
        drain(); app.undoEditing(nil); precondition(editor.string == "a\r\nb\nc")
        editor.undoManager!.removeAllActions(); editor.string = "keep\nremove\nkeep\nremove"; doc.bookmarks.positions = [:]; doc.bookmarks.toggle(0); doc.bookmarks.toggle(2)
        let keptMarks = doc.bookmarks.positions
        app.removeUnbookmarkedLines(nil); precondition(editor.string == "keep\nkeep\n" && doc.bookmarks.lines == [0, 1])
        drain(); app.undoEditing(nil); precondition(editor.string == "keep\nremove\nkeep\nremove" && doc.bookmarks.positions == keptMarks)
        editor.undoManager!.removeAllActions(); editor.string = "a\r\nb\nc"; doc.bookmarks.positions = [:]
        // A margin menu moves the active line without toggling a bookmark until a command is chosen.
        let ruler = editor.enclosingScrollView!.verticalRulerView as! LineRuler
        editor.layoutManager!.ensureLayout(for: editor.textContainer!)
        let y = editor.layoutManager!.lineFragmentRect(forGlyphAt: editor.layoutManager!.glyphIndexForCharacter(at: 3), effectiveRange: nil).midY + editor.textContainerOrigin.y - editor.enclosingScrollView!.contentView.bounds.origin.y
        let point = ruler.convert(NSPoint(x: 5, y: y), to: nil)
        let event = NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [], timestamp: 0, windowNumber: app.window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        precondition(ruler.menu(for: event)?.items.count == 11 && editor.selectedRange().location == 3)
        editor.undoManager!.removeAllActions(); editor.string = String(repeating: "abc\n", count: 3000); doc.bookmarks.positions = [:]
        for line in stride(from: 0, to: 3000, by: 2) { doc.bookmarks.toggle(line) }
        let large = editor.string
        app.removeBookmarkedLines(nil); doc.bookmarks.toggle(1)
        wait { app.pendingBookmarkLineOperation == nil }; precondition(editor.string == large)
        app.cutBookmarkedLines(nil); board.writeString("new clipboard")
        wait { app.pendingBookmarkLineOperation == nil }; precondition(editor.string == large && board.readString() == "new clipboard")
        app.removeBookmarkedLines(nil); precondition(app.pendingBookmarkLineOperation != nil); app.cancelBookmarkLineOperation(nil)
        app.copyBookmarkedLines(nil); wait { app.pendingBookmarkLineOperation == nil }; precondition(editor.string == large)
        app.removeBookmarkedLines(nil); app.newDocument(nil)
        wait { app.pendingBookmarkLineOperation == nil }; precondition(editor.string == large && app.editors[1].string.isEmpty)
        print("Bookmark menu/margin, atomic undo including removed and later marks, marker-only edits, clipboard isolation, readonly, cancellation and stale guards passed")
    }
}
