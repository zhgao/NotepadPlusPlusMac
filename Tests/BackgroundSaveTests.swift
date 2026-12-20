import AppKit

@main struct BackgroundSaveTests {
    static func main() throws {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let app = App()
        app.sessionDirectoryOverride = root
        app.sessionPersistenceEnabled = false
        app.recoveryDiscoveryEnabled = false
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs
        app.tabs.delegate = app
        app.makeMenu()
        let menu = NSApp.mainMenu!.items.compactMap(\.submenu).first { $0.title == "文件" }!
        let cancel = menu.item(withTitle: "取消当前保存准备")!
        let file = root.appendingPathComponent("large.sql")
        let original = Data("old".utf8)
        try original.write(to: file)
        app.openFiles([file])
        let doc = app.documents[app.current], editor = app.editors[app.current]
        let text = String(repeating: "SELECT '中文🙂';\r\n", count: 20000)
        editor.string = text
        doc.dirty = true
        var errors = [Error](), writes = 0
        app.reportSaveError = { errors.append($0) }
        app.writeDocument = { data, url, version in
            writes += 1
            try FileSaveSafety.write(data, to: url, expected: version)
        }
        func wait() {
            let end = Date().addingTimeInterval(8)
            while doc.pendingSave != nil && Date() < end {
                RunLoop.main.run(until: Date().addingTimeInterval(0.005))
            }
            precondition(doc.pendingSave == nil)
        }
        func bytes() -> Data { try! Data(contentsOf: file) }
        app.saveDocument(nil)
        precondition(doc.pendingSave != nil && bytes() == original && app.validateMenuItem(cancel))
        precondition(app.status.stringValue.contains("正在准备保存"))
        menu.performActionForItem(at: menu.index(of: cancel))
        precondition(doc.pendingSave == nil && !app.validateMenuItem(cancel))
        app.saveDocument(nil)
        editor.insertText("later", replacementRange: NSRange(location: 0, length: 0))
        app.newDocument(nil)
        app.moveDocumentTab(from: 0, to: 1)
        wait()
        precondition(doc.dirty && editor.string == "later" + text && doc.diskSnapshot == Data(text.utf8))
        precondition(writes == 1 && bytes() == doc.diskSnapshot && errors.isEmpty)
        app.tabs.selectTabViewItem(at: 1)
        app.saveDocument(nil)
        editor.insertText("new", replacementRange: NSRange(location: 0, length: 0))
        app.saveDocument(nil)
        wait()
        precondition(writes == 2 && !doc.dirty && bytes() == Data(editor.string.utf8))
        // A same-length replacement via text storage does not need to send
        // textDidChange to invalidate the fast path.
        doc.dirty = true
        let prior = Data(editor.string.utf8)
        app.saveDocument(nil)
        editor.textStorage!.replaceCharacters(in: NSRange(location: 0, length: 1), with: "Z")
        wait()
        precondition(doc.dirty && bytes() == prior && doc.diskSnapshot == prior && writes == 3)
        let external = Data("external".utf8)
        try external.write(to: file, options: .atomic)
        doc.dirty = true
        var confirms = 0
        app.confirmDiskOverwrite = { _ in confirms += 1; return false }
        app.saveDocument(nil)
        wait()
        precondition(confirms == 1 && doc.dirty && bytes() == external && writes == 3)
        try doc.diskSnapshot!.write(to: file, options: .atomic)
        let before = bytes()
        doc.encodingWarning = "check"
        editor.insertText("é", replacementRange: NSRange(location: 0, length: 0))
        app.confirmAmbiguousEncoding = { _ in
            editor.string = "e\u{301}" + String(editor.string.dropFirst())
            return true
        }
        app.saveDocument(nil)
        wait()
        precondition(errors.count == 1 && doc.dirty && bytes() == before && writes == 3)
        app.confirmAmbiguousEncoding = { _ in
            try! external.write(to: file, options: .atomic)
            return true
        }
        app.saveDocument(nil)
        wait()
        precondition(errors.count == 2 && doc.dirty && bytes() == external)
        try before.write(to: file)
        doc.encodingWarning = nil
        app.saveDocument(nil)
        try app.reloadFromDisk(1)
        precondition(doc.pendingSave == nil && !doc.dirty)
        doc.dirty = true
        app.saveDocument(nil)
        precondition(doc.pendingSave != nil)
        app.closeDocuments([1], confirming: { _ in true })
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        precondition(doc.pendingSave == nil && bytes() == before && errors.count == 2)
    }
}
