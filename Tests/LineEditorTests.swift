import AppKit

@main struct Tests {
    static func main() {
        let app = NSApplication.shared; app.setActivationPolicy(.regular)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        let editor = NSTextView(frame: window.contentView!.bounds); editor.allowsUndo = true; window.contentView = editor
        window.makeKeyAndOrderFront(nil); window.makeFirstResponder(editor)
        editor.string = "first\r\nsecond"; editor.setSelectedRange(NSRange(location: 1, length: 0))
        LineEditor.apply(LineOperations.duplicate(editor.string, selection: editor.selectedRange()), to: editor)
        precondition(editor.string == "first\r\nfirst\r\nsecond")
        editor.undoManager?.undo(); precondition(editor.string == "first\r\nsecond")
        editor.setSelectedRange(NSRange(location: 8, length: 0))
        LineEditor.apply(LineOperations.delete(editor.string, selection: editor.selectedRange()), to: editor)
        precondition(editor.string == "first")
        editor.undoManager?.undo(); precondition(editor.string == "first\r\nsecond")
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        LineEditor.apply(LineOperations.move(editor.string, selection: editor.selectedRange(), up: false), to: editor)
        precondition(editor.string == "second\r\nfirst")
        editor.undoManager?.undo(); precondition(editor.string == "first\r\nsecond")
        print("Line editor AppKit tests passed")
    }
}
