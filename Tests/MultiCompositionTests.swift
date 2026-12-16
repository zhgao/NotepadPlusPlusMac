import AppKit

@main struct Tests {
    static func main() {
        _ = NSApplication.shared
        let app = App()
        app.recoveryDiscoveryEnabled = false
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        app.sessionDirectoryOverride = root
        defer { try? FileManager.default.removeItem(at: root) }
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 250), styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs
        app.newDocument(nil)
        let view = app.editors[0] as! SQLTextView, doc = app.documents[0]
        let original = "甲A\r\n乙😀\r\n丙B"
        let selections = ["A", "😀", "B"].map { MultiSelection.Selection((original as NSString).range(of: $0)) }
        let automatic = NSRange(location: NSNotFound, length: 0)
        func mark(_ value: String, _ range: NSRange? = nil) {
            view.setMarkedText(NSAttributedString(string: value), selectedRange: NSRange(location: value.utf16.count, length: 0), replacementRange: range ?? automatic)
        }
        func reset() {
            view.string = original
            view.setEditingSelections(selections)
            view.undoManager!.removeAllActions()
            doc.dirty = false
        }
        reset()
        doc.bookmarks.toggle(1)
        let marks = doc.bookmarks.positions
        mark("n")
        precondition(view.hasMarkedText() && view.string == "甲n\r\n乙😀\r\n丙B")
        mark("ni hao", view.markedRange())
        precondition(view.string == "甲ni hao\r\n乙😀\r\n丙B")
        precondition(view.committedString == original && !doc.dirty && !view.undoManager!.canUndo)
        view.insertText(NSAttributedString(string: "你好"), replacementRange: view.markedRange())
        let result = "甲你好\r\n乙你好\r\n丙你好"
        precondition(view.string == result && !view.hasMarkedText() && doc.dirty)
        precondition(view.editingSelections.count == 3 && doc.bookmarks.positions == marks)
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        view.undoManager!.undo()
        precondition(view.string == original && view.editingSelections == selections && doc.bookmarks.positions == marks)
        view.undoManager!.redo()
        precondition(view.string == result)
        reset()
        mark("zhong")
        view.cancelOperation(nil)
        precondition(view.string == original && view.editingSelections == selections && !doc.dirty && !view.undoManager!.canUndo)
        mark("a")
        mark("")
        precondition(view.string == original && view.editingSelections == selections)
        mark("好")
        view.unmarkText()
        precondition(view.string == "甲好\r\n乙好\r\n丙好")
        reset()
        mark("zhong")
        app.toggleReadOnly(nil)
        precondition(view.string == original && !view.isEditable && !view.hasMarkedText())
        mark("readonly")
        precondition(!view.hasMarkedText() && view.string == original)
        view.isEditable = true
        reset()
        doc.dirty = true
        mark("temporary")
        app.saveRecovery()
        let directory = root.appendingPathComponent("Recovery")
        let deadline = Date().addingTimeInterval(3)
        var backup: RecoveryDocument?
        while Date() < deadline && backup == nil {
            if let file = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).first {
                backup = try? RecoveryStore.load(from: file).documents.first
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
        precondition(backup?.text == original && backup?.cursor == 1 && backup?.selectionLength == 1)
        precondition(backup?.selections?.restore(in: original as NSString, primary: selections[0].range) == selections)
        let file = root.appendingPathComponent("draft.txt")
        doc.url = file
        precondition(app.save(0, forcePanel: false))
        precondition((try? Data(contentsOf: file)) == Data(original.utf8))
        view.string = "new document"
        precondition(view.composition == nil && !view.hasMarkedText() && view.string == "new document")
        reset()
        mark("qu")
        app.undoEditing(nil)
        precondition(view.string == original && !view.hasMarkedText() && view.editingSelections == selections)
        view.clearAdditionalSelections()
        view.string = "a\nb"
        view.setEditingSelections(MultiSelection.rectangle(view.string, firstLine: 0, lastLine: 1, columns: 3..<3, tabWidth: 4))
        mark("han")
        view.insertText("汉", replacementRange: automatic)
        precondition(view.string == "a  汉\nb  汉")
        print("Multi-selection composition, commit, cancellation, undo, read-only and virtual space passed")
    }
}
