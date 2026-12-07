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
        print("Read-only undo and redo protection passed")
    }
}
