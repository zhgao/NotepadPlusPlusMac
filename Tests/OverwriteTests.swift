import AppKit

@main struct OverwriteTests {
    static func main() {
        let application = NSApplication.shared, app = App()
        let originalDelegate = application.delegate, originalMenu = application.mainMenu
        application.delegate = app
        defer { application.delegate = originalDelegate; application.mainMenu = originalMenu }
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 360),
                              styleMask: [.titled], backing: .buffered, defer: false)
        let stack = NSStackView(views: [app.tabs, app.makeStatusRow()])
        stack.orientation = .vertical
        app.window.contentView = stack
        app.tabs.delegate = app
        app.makeMenu()
        app.newDocument(nil)
        let editor = app.editors[0] as! SQLTextView
        app.window.makeKeyAndOrderFront(nil)
        app.window.makeFirstResponder(editor)
        let menu = application.mainMenu!.items.first { $0.submenu?.title == "编辑" }!.submenu!
        let item = menu.items.first { $0.action == #selector(App.toggleOverwrite(_:)) }!
        let auto = NSRange(location: NSNotFound, length: 0)
        func type(_ text: String) { editor.insertText(text, replacementRange: auto) }
        func prepare(_ text: String, _ index: Int = 0, length: Int = 0) {
            editor.string = text
            editor.setSelectedRange(NSRange(location: index, length: length))
            editor.undoManager!.removeAllActions()
        }
        func tick() { RunLoop.main.run(until: Date().addingTimeInterval(0.04)) }
        prepare("abcd", 2)
        precondition(app.typingModeButton.title == "INS")
        app.typingModeButton.performClick(nil)
        precondition(editor.overwriteMode && app.typingModeButton.title == "OVR" && app.validateMenuItem(item) && item.state == .on)
        type("xyz")
        precondition(editor.string == "abxyz" && editor.selectedRange().location == 5)
        tick()
        editor.undoManager!.undo()
        precondition(editor.string == "abcd")
        editor.undoManager!.redo()
        precondition(editor.string == "abxyz")
        prepare("中👩🏽‍💻e\u{301}Z\r\n尾", 1)
        type("甲乙")
        precondition(editor.string == "中甲乙Z\r\n尾")
        type("123")
        precondition(editor.string == "中甲乙123\r\n尾")
        prepare("abc", 1)
        editor.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: app.window.windowNumber, context: nil,
            characters: "x", charactersIgnoringModifiers: "x", isARepeat: false, keyCode: 7)!)
        precondition(editor.string == "axc", editor.string)
        prepare("xyz", 0, length: 1)
        type("中文")
        precondition(editor.string == "中文yz")
        prepare("abc", 1)
        type("\n")
        precondition(editor.string == "a\nbc")
        prepare("abc", 1)
        editor.insertText("new", replacementRange: NSRange(location: 1, length: 0))
        precondition(editor.string == "anewbc")
        func mark() {
            editor.setMarkedText("nihao", selectedRange: NSRange(location: 5, length: 0), replacementRange: auto)
            precondition(editor.hasMarkedText() && !app.validateMenuItem(item))
        }
        prepare("A123", 1)
        mark()
        precondition(editor.committedString == "A123")
        editor.cancelOperation(nil)
        precondition(editor.string == "A123" && !editor.undoManager!.canUndo)
        mark()
        editor.insertText("你好", replacementRange: editor.markedRange())
        precondition(editor.string == "A你好3")
        tick()
        editor.undoManager!.undo()
        precondition(editor.string == "A123")
        prepare("abc\ndef")
        editor.setEditingSelections([0, 4].map { .init(NSRange(location: $0, length: 0)) })
        mark()
        editor.insertText("你", replacementRange: editor.markedRange())
        precondition(editor.string == "你bc\n你ef")
        tick()
        editor.undoManager!.undo()
        precondition(editor.string == "abc\ndef" && editor.editingSelections.count == 2)
        editor.pasteMultipleText("!")
        precondition(editor.string == "!abc\n!def")
        prepare("abcd")
        editor.setEditingSelections([0, 1].map { .init(NSRange(location: $0, length: 0)) })
        type("XY")
        precondition(editor.string == "XYXYd")
        tick()
        editor.undoManager!.undo()
        precondition(editor.string == "abcd" && editor.editingSelections.map { $0.range.location } == [0, 1])
        prepare("a\r\nb")
        editor.setEditingSelections(MultiSelection.rectangle(editor.string, firstLine: 0, lastLine: 1,
                                                            columns: 3..<3, tabWidth: 4))
        type("甲")
        precondition(editor.string == "a  甲\r\nb  甲")
        prepare("abc")
        editor.isEditable = false
        app.updateStatus()
        type("X")
        precondition(editor.string == "abc" && !app.validateMenuItem(item) && !app.typingModeButton.isEnabled)
        editor.isEditable = true
        app.newDocument(nil)
        precondition(app.typingModeButton.title == "INS")
        app.tabs.selectTabViewItem(at: 0)
        precondition(app.typingModeButton.title == "OVR")
        app.window.makeFirstResponder(editor)
        let key = String(UnicodeScalar(NSInsertFunctionKey)!)
        editor.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .function,
            timestamp: 0, windowNumber: app.window.windowNumber, context: nil, characters: key,
            charactersIgnoringModifiers: key, isARepeat: false, keyCode: 114)!)
        precondition(!editor.overwriteMode && app.typingModeButton.title == "INS")
        type("X")
        precondition(editor.string == "Xabc")
    }
}
