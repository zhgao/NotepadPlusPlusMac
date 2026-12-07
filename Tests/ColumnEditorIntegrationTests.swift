import AppKit
@main struct Tests {
    static func wait(_ condition: () -> Bool) { let end = Date().addingTimeInterval(8); while !condition() && Date() < end { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) }; precondition(condition(), "Column preparation did not complete") }
    static func drain() { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.06)) }
    static func main() {
        let application = NSApplication.shared, oldDelegate = NSApplication.shared.delegate, oldMenu = NSApplication.shared.mainMenu
        let name = "ColumnEditor." + UUID().uuidString, defaults: UserDefaults
        defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name); application.delegate = oldDelegate; application.mainMenu = oldMenu }
        let app = App(viewPreferences: defaults); app.indentationDefaults = defaults; app.indentationSettings = IndentationSettings(width: 4)
        application.delegate = app
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs; app.newDocument(nil); app.makeMenu(); app.window.makeKeyAndOrderFront(nil)
        let editor = app.editors[0] as! SQLTextView
        app.window.makeFirstResponder(editor)
        let item = NSApp.mainMenu!.items.compactMap(\.submenu).first { $0.title == "编辑" }!.items.first { $0.action == #selector(App.showColumnEditor(_:)) }!
        editor.string = "a\nb\nc"; editor.setSelectedRange(NSRange(location: 0, length: 0))
        precondition(application.sendAction(item.action!, to: nil, from: item))
        let panel = app.columnEditorPanel!
        precondition(panel.panel.sheetParent === app.window && !panel.initial.isEnabled)
        panel.mode.selectItem(at: 1); panel.modeChanged(nil)
        panel.initial.stringValue = "8"; panel.repeats.stringValue = "2"; panel.leading.selectItem(at: 1); panel.optionsChanged(nil)
        panel.preview(nil); wait { !panel.isPreparing }
        precondition(panel.message.stringValue.contains("8 | 8 | 9") && editor.string == "a\nb\nc")
        panel.insert(nil); wait { app.columnEditorPanel == nil }
        precondition(editor.string == "8a\n8b\n9c" && editor.multipleSelections == nil)
        drain(); app.undoEditing(nil); precondition(editor.string == "a\nb\nc" && editor.selectedRange().location == 0)
        app.redoEditing(nil); precondition(editor.string == "8a\n8b\n9c")
        let saved = ColumnEditorPanel.State.load(from: defaults)
        precondition(saved.mode == 1 && saved.initial == "8" && saved.repeats == "2" && saved.leading == 1)
        editor.undoManager!.removeAllActions(); editor.string = "id\nid\nid"
        let selections = [MultiSelection.Selection(NSRange(location: 0, length: 2)), .init(NSRange(location: 3, length: 2)), .init(NSRange(location: 6, length: 2))]
        editor.setEditingSelections(selections); app.documents[0].bookmarks.toggle(2)
        let marks = app.documents[0].bookmarks.positions
        app.showColumnEditor(nil)
        let explicit = app.columnEditorPanel!
        explicit.mode.selectItem(at: 1); explicit.modeChanged(nil); explicit.initial.stringValue = "10"; explicit.step.stringValue = "1"; explicit.repeats.stringValue = "1"
        explicit.radix.selectItem(at: 1); explicit.radixChanged(nil)
        precondition(explicit.initial.stringValue == "A", "Changing base must preserve numeric value")
        explicit.insert(nil); wait { app.columnEditorPanel == nil }
        precondition(editor.string == "A\nB\nC" && editor.multipleCopyText() == "A\nB\nC")
        drain(); app.undoEditing(nil)
        precondition(editor.string == "id\nid\nid" && editor.editingSelections == selections && app.documents[0].bookmarks.positions == marks)
        app.showColumnEditor(nil)
        let stale = app.columnEditorPanel!
        stale.mode.selectItem(at: 0); stale.modeChanged(nil); stale.text.stringValue = "X"
        stale.preview(nil); wait { !stale.isPreparing }
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        stale.insert(nil)
        precondition(stale.message.stringValue.contains("已改变") && editor.string == "id\nid\nid")
        stale.cancel(nil); precondition(app.columnEditorPanel == nil && app.window.attachedSheet == nil)
        app.showColumnEditor(nil)
        let invalid = app.columnEditorPanel!
        invalid.mode.selectItem(at: 1); invalid.modeChanged(nil); invalid.initial.stringValue = "not-a-number"
        invalid.insert(nil); precondition(invalid.message.stringValue.contains("不是有效") && !invalid.isPreparing)
        invalid.initial.stringValue = String(Int64.max); invalid.radix.selectItem(at: 0); invalid.optionsChanged(nil); invalid.step.stringValue = "1"
        invalid.insert(nil); wait { !invalid.isPreparing }
        precondition(invalid.message.stringValue.contains("超出") && editor.string == "id\nid\nid")
        invalid.cancel(nil)
        editor.isEditable = false; precondition(!app.validateMenuItem(item)); app.showColumnEditor(nil); precondition(app.columnEditorPanel == nil)
        ColumnEditorPanel.State(text: String(repeating: "x", count: 64_001)).save(to: defaults)
        precondition(ColumnEditorPanel.State.load(from: defaults).text.isEmpty)
        let malformed = ColumnEditorPanel(source: "", selections: [.init(NSRange(location: 0, length: 0))], tabWidth: 4, onApply: { _ in nil })
        malformed.restore(.init(mode: -1, radix: 9, leading: -1))
        precondition(malformed.mode.indexOfSelectedItem == 0 && malformed.radix.indexOfSelectedItem == 0 && malformed.leading.indexOfSelectedItem == 0)
        print("Native sheet/menu, preview, radix conversion, persisted options, implicit/explicit insertion, undo selections/bookmarks, stale guards and readonly passed")
    }
}
