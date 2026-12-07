import AppKit

@main struct Tests {
    static func main() {
        let application = NSApplication.shared
        application.setActivationPolicy(.regular)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 250), styleMask: [.titled], backing: .buffered, defer: false)
        let delegate = App()
        delegate.window = window
        delegate.newDocument(nil)
        let editor = delegate.editors[0]
        window.contentView = editor
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(editor)
        editor.string = "original"
        editor.setSelectedRange(NSRange(location: 8, length: 0))
        editor.insertText(" edited", replacementRange: editor.selectedRange())
        _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        precondition(editor.undoManager?.canUndo == true)
        editor.isEditable = false
        application.sendAction(#selector(App.undoEditing(_:)), to: delegate, from: nil)
        precondition(editor.string == "original edited", "Undo changed a read-only document")
        editor.isEditable = true
        application.sendAction(#selector(App.undoEditing(_:)), to: delegate, from: nil)
        precondition(editor.string == "original")
        editor.isEditable = false
        application.sendAction(#selector(App.redoEditing(_:)), to: delegate, from: nil)
        precondition(editor.string == "original", "Redo changed a read-only document")
        editor.isEditable = true
        application.sendAction(#selector(App.redoEditing(_:)), to: delegate, from: nil)
        precondition(editor.string == "original edited")
        editor.string = "f(')')"
        editor.setSelectedRange(NSRange(location: 1, length: 0))
        delegate.documents[0].language = .python
        editor.isEditable = false
        delegate.goToMatchingBracket(nil)
        let deadline = Date().addingTimeInterval(2)
        while editor.selectedRange() != NSRange(location: 5, length: 1) && Date() < deadline {
            _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
        precondition(editor.selectedRange() == NSRange(location: 5, length: 1) && editor.string == "f(')')" && !editor.isEditable)
        print("Read-only undo protection and bracket navigation passed")
    }
}
