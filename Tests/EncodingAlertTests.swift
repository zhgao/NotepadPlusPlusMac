import AppKit

@main struct Tests {
    static func main() throws {
        _ = NSApplication.shared
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let file = root.appendingPathComponent("example.sql")
        let source = "SELECT '中文'"
        let original = TextFileCodec.encode(source, format: .gb18030)!
        try original.write(to: file)
        let app = App()
        app.sessionDirectoryOverride = root
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs
        app.openFiles([file])
        app.window.makeKeyAndOrderFront(nil)
        let i = app.current, doc = app.documents[i], editor = app.editors[i] as! SQLTextView
        precondition(doc.format == .gb18030 && editor.string == source)
        let undo = editor.undoManager!
        undo.removeAllActions()
        // The exact round-trip mapping varies across system GB18030 versions.
        let marker = ["\u{E5E5}", "\u{E78D}", "\u{FEFF}", "\u{FFFE}"].first {
            TextFileCodec.encode($0 + source, format: .gb18030) == nil
        }!
        let draft = marker + source
        editor.insertText(marker, replacementRange: NSRange(location: 0, length: 0))
        precondition(doc.dirty && editor.string == draft)
        func checkAlert(_ expected: String, action: () -> Void) {
            func contains(_ view: NSView) -> Bool {
                if let field = view as? NSTextField, field.stringValue.contains(expected) { return true }
                return view.subviews.contains(where: contains)
            }
            let deadline = Date().addingTimeInterval(5)
            var observed = false
            let timer = Timer(timeInterval: 0.05, repeats: true) { timer in
                precondition(Date() < deadline, "Missing encoding alert")
                guard let window = NSApp.modalWindow, let content = window.contentView else { return }
                observed = contains(content)
                timer.invalidate()
                NSApp.stopModal()
            }
            RunLoop.main.add(timer, forMode: .modalPanel)
            action()
            timer.invalidate()
            precondition(observed, expected)
        }
        checkAlert("当前编码无法保存部分字符") {
            precondition(!app.save(i, forcePanel: false))
        }
        precondition(doc.diskSnapshot == original && (try? Data(contentsOf: file)) == original)
        precondition(doc.dirty && editor.string == draft && undo.canUndo)
        undo.undo()
        precondition(editor.string == source && undo.canRedo)
        undo.redo()
        precondition(editor.string == draft)
        func convert(_ format: TextFileCodec.Format) {
            let item = NSMenuItem()
            item.tag = TextFileCodec.Format.allCases.firstIndex(of: format)!
            app.convertEncoding(item)
        }
        convert(.utf8)
        checkAlert("无法无损转换编码") { convert(.gb18030) }
        precondition(doc.format == .utf8 && doc.dirty && editor.string == draft)
        precondition((try? Data(contentsOf: file)) == original)
        precondition(app.save(i, forcePanel: false))
        precondition((try? Data(contentsOf: file)) == Data(draft.utf8) && !doc.dirty)
    }
}
