import AppKit

@main struct Tests {
    static func main() {
        let application = NSApplication.shared; application.setActivationPolicy(.regular)
        let delegate = App(); delegate.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        delegate.newDocument(nil)
        let editor = delegate.editors[0] as! SQLTextView
        delegate.window.contentView = editor; delegate.window.makeKeyAndOrderFront(nil); delegate.window.makeFirstResponder(editor)
        editor.string = "一\r\ntwo\r\nthree"; editor.setSelectedRange(NSRange(location: 0, length: 8))
        editor.insertTab(nil); precondition(editor.string == "\t一\r\n\ttwo\r\nthree")
        _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        editor.insertBacktab(nil); precondition(editor.string == "一\r\ntwo\r\nthree")
        _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        editor.undoManager?.undo(); precondition(editor.string == "\t一\r\n\ttwo\r\nthree")
        print("Multiline indent AppKit tests passed")
    }
}
