import AppKit

@main struct KeyboardRectangleTests {
    static func main() {
        _ = NSApplication.shared
        let app = App()
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 280),
                              styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs
        app.newDocument(nil)
        let editor = app.editors[0] as! SQLTextView
        editor.textContainer?.widthTracksTextView = false
        editor.multiIndentation = { IndentationSettings(width: 4) }
        let original = "中X\r\n01Y\r\n\tZ\r\ns\r\n🙂Q"
        editor.string = original
        app.window.makeKeyAndOrderFront(nil)
        app.window.makeFirstResponder(editor)
        let menu = NSMenu()
        app.addRectangleCommands(to: menu)
        let left = NSLeftArrowFunctionKey, right = NSRightArrowFunctionKey
        let up = NSUpArrowFunctionKey, down = NSDownArrowFunctionKey
        func press(_ key: Int) {
            let item = menu.items.first { $0.tag == key }!
            precondition(item.keyEquivalentModifierMask.contains([.command, .option, .shift]))
            precondition(app.validateMenuItem(item))
            precondition(NSApp.sendAction(item.action!, to: app, from: item))
        }
        editor.setSelectedRange(NSRange(location: 1, length: 0))
        let item = menu.items.first { $0.tag == right }!
        item.target = app
        let arrow = String(UnicodeScalar(right)!)
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero,
            modifierFlags: [.command, .option, .shift, .numericPad, .function],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: app.window.windowNumber,
            context: nil, characters: arrow, charactersIgnoringModifiers: arrow, isARepeat: false, keyCode: 124)!
        precondition(menu.performKeyEquivalent(with: event))
        for _ in 0..<4 { press(down) }
        precondition(editor.multipleCopyText() == "X\nY\n \n \nQ")
        let selections = editor.editingSelections
        precondition(selections.allSatisfy { $0.columns == 2..<3 })
        editor.insertText("!", replacementRange: NSRange(location: NSNotFound, length: 0))
        precondition(editor.string == "中!\r\n01!\r\n  ! Z\r\ns !\r\n🙂!")
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        editor.undoManager!.undo()
        precondition(editor.string == original && editor.editingSelections == selections)
        editor.setSelectedRange(NSRange(location: 6, length: 0))
        press(up)
        press(left)
        precondition(editor.multipleCopyText() == "中\n1")
        press(right)
        press(right)
        press(down)
        press(down)
        precondition(editor.multipleCopyText() == "Y\n ")
        press(right)
        press(right)
        press(down)
        let padded = editor.editingSelections
        precondition(padded.map { editor.trailingVirtualCells($0) } == [2, 0, 3])
        precondition(editor.multipleCopyText() == "Y  \n  Z\n   ")
        editor.cancelOperation(nil)
        precondition(editor.multipleSelections == nil && editor.keyboardRectangle == nil)
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        editor.isEditable = false
        press(down)
        press(right)
        precondition(editor.multipleCopyText() == "中\n0" && editor.string == original)
        editor.textContainer?.widthTracksTextView = true
        precondition(!app.validateMenuItem(menu.items[0]))
        editor.textContainer?.widthTracksTextView = false
        editor.setEditingSelections([.init(NSRange(location: 0, length: 0)), .init(NSRange(location: 5, length: 0))])
        precondition(!app.validateMenuItem(menu.items[0]))
        editor.isEditable = true
        editor.string = String(repeating: "x\n", count: 1000)
        editor.setEditingSelections(MultiSelection.rectangle(editor.string, firstLine: 0, lastLine: 999,
                                                            columns: 1..<2, tabWidth: 4))
        var warning = ""
        editor.onMultipleStatus = { warning = $0 }
        press(down)
        precondition(editor.editingSelections.count == 1000 && warning.contains("1000"))
        press(up)
        precondition(editor.editingSelections.count == 999)
        editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
        press(right)
        press(up)
        precondition(editor.multipleCopyText() == "x\n ")
    }
}
