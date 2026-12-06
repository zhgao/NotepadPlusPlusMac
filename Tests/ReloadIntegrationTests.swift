import AppKit

@main struct Tests {
    static func main() throws {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("reload.sql")
        try Data("SELECT original".utf8).write(to: file)
        let app = App()
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 250), styleMask: [.titled], backing: .buffered, defer: false)
        app.newDocument(nil)
        app.openFiles([file])
        let index = app.current, editor = app.editors[index], document = app.documents[index]
        editor.setSelectedRange(NSRange(location: 10, length: 0))
        document.bookmarks.toggle(0)
        let changed = "新值😀"
        try Data(changed.utf8).write(to: file)
        app.reloadDocument(nil)
        precondition(editor.string == changed && !document.dirty && document.bookmarks.lines.isEmpty)
        precondition(editor.selectedRange().location == (changed as NSString).length)
        precondition(document.diskSnapshot == Data(changed.utf8))
        try Data([0xff, 0xff, 0xff]).write(to: file)
        do {
            try app.reloadFromDisk(index)
            fatalError("Invalid UTF-8 accepted")
        } catch {}
        precondition(editor.string == changed && document.diskSnapshot == Data(changed.utf8))
        print("Disk reload and failure preservation passed")
    }
}
