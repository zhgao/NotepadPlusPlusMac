import AppKit

@main struct Tests {
    static func main() {
        _ = NSApplication.shared
        let app = App()
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs
        app.newDocument(nil)
        let editor = app.editors[0] as! SQLTextView
        editor.multiIndentation = { IndentationSettings(width: 4) }
        editor.textContainer?.widthTracksTextView = false
        editor.string = "\tX\n\tY"
        app.window.makeKeyAndOrderFront(nil)
        app.window.makeFirstResponder(editor)
        app.window.displayIfNeeded()
        func edge(_ i: Int) -> NSRect {
            app.window.convertFromScreen(editor.firstRect(forCharacterRange: NSRange(location: i, length: 0), actualRange: nil))
        }
        func mouse(_ type: NSEvent.EventType, _ offset: Int, _ fraction: CGFloat) -> NSEvent {
            let start = edge(offset), end = edge(offset + 1)
            precondition(end.minX > start.minX)
            let point = NSPoint(x: start.minX + (end.minX - start.minX) * fraction, y: start.midY)
            return NSEvent.mouseEvent(with: type, location: point, modifierFlags: .option,
                                      timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: app.window.windowNumber,
                                      context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }
        let down = mouse(.leftMouseDown, 0, 0.25)
        app.window.postEvent(mouse(.leftMouseUp, 3, 0.75), atStart: true)
        precondition(editor.handleMultipleMouseDown(down))
        precondition(editor.editingSelections.count == 2)
        precondition(editor.editingSelections.allSatisfy { $0.columns == 1..<3 && $0.prefix == 1 && $0.suffix == 1 })
        precondition(editor.multipleCopyText() == "  \n  ")
        print("Option drag resolves partial tabs in the native text layout")
    }
}
