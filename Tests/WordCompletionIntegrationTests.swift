import AppKit
@main struct Tests {
    static func main() {
        _ = NSApplication.shared
        let app = App()
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        app.newDocument(nil)
        let editor = app.editors[0]
        app.window.contentView = editor
        app.window.makeKeyAndOrderFront(nil)
        app.window.makeFirstResponder(editor)
        app.documents[0].language = .python
        editor.string = "ret"
        editor.setSelectedRange(NSRange(location: 3, length: 0))
        var selected = 0
        let candidates = editor.completions(forPartialWordRange: NSRange(location: 0, length: 3), indexOfSelectedItem: &selected)
        precondition(candidates?.contains("return") == true)
        editor.insertCompletion("return", forPartialWordRange: NSRange(location: 0, length: 3), movement: NSReturnTextMovement, isFinal: true)
        precondition(editor.string == "return")
        _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        precondition(editor.undoManager?.canUndo == true)
        editor.undoManager?.undo()
        precondition(editor.string == "ret")
        editor.isEditable = false
        let locked = app.textView(editor, completions: [], forPartialWordRange: NSRange(location: 0, length: 3), indexOfSelectedItem: &selected)
        precondition(locked.isEmpty && editor.string == "ret")
        print("Native completion delegate and read-only tests passed")
    }
}
