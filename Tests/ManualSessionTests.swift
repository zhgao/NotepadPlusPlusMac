import AppKit

@main struct ManualSessionTests {
    static func main() throws {
        _ = NSApplication.shared
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let base = root.appendingPathComponent("project", isDirectory: true)
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        func makeApp() -> App {
            let app = App()
            app.sessionDirectoryOverride = root
            app.sessionPersistenceEnabled = false
            app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 450),
                                  styleMask: [.titled], backing: .buffered, defer: false)
            app.window.contentView = app.tabs
            app.tabs.delegate = app
            app.newDocument(nil)
            return app
        }
        func load(_ url: URL, into app: App) throws -> Int {
            var result: Result<Int, Error>?
            app.loadManualSession(url) { result = $0 }
            let deadline = Date().addingTimeInterval(6)
            while result == nil && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
            precondition(result != nil && app.fileOpening.active == nil)
            return try result!.get()
        }
        let original = makeApp()
        original.makeMenu()
        let menu = NSApp.mainMenu!.items.compactMap(\.submenu).first { $0.title == "文件" }!
        let save = menu.item(withTitle: "保存会话…")!
        precondition(!original.validateMenuItem(save) && menu.item(withTitle: "加载会话…") != nil)
        let sql = base.appendingPathComponent("中文 & A.sql")
        let notes = base.appendingPathComponent("note.txt")
        let gone = base.appendingPathComponent("gone.txt")
        let session = base.appendingPathComponent("test.session")
        let raw = Data([0x53,0x51,0x4c,0x0a,0xa4,0xa4,0xa4,0xe5])
        try raw.write(to: sql)
        try Data("notes".utf8).write(to: notes)
        try Data("gone".utf8).write(to: gone)
        original.editors[0].insertText("private scratch", replacementRange: NSRange(location: 0, length: 0))
        original.openFiles([notes, gone])
        original.editors[1].insertText("private draft", replacementRange: NSRange(location: 0, length: 0))
        original.openFiles([sql], preferred: .big5)
        original.moveDocumentTab(from: 3, to: 1)
        original.editors[1].setSelectedRange(NSRange(location: 4, length: 2))
        original.documents[1].bookmarks.add(lines: [1])
        original.toggleReadOnly(nil)
        precondition(original.validateMenuItem(save))
        do { try original.writeManualSession(to: sql); fatalError("Overwrote source") } catch {}
        precondition((try? Data(contentsOf: sql)) == raw)
        try original.writeManualSession(to: session)
        let xml = try String(contentsOf: session, encoding: .utf8)
        precondition(xml.contains("中文 &amp; A.sql") && !xml.contains(root.path) && !xml.contains("private"))
        let parsed = try ManualSession.read(session)
        precondition(parsed.entries.count == 3 && parsed.selected == 0 && parsed.entries.allSatisfy { $0.state.draft == nil })
        let moved = root.appendingPathComponent("moved", isDirectory: true)
        try fm.moveItem(at: base, to: moved)
        try fm.removeItem(at: moved.appendingPathComponent("gone.txt"))
        let url = moved.appendingPathComponent("test.session")
        let restored = makeApp()
        let scratch = restored.editors[0]
        scratch.insertText("keep", replacementRange: NSRange(location: 0, length: 0))
        let failed = try load(url, into: restored)
        precondition(failed == 1 && restored.documents.count == 3 && restored.current == 1)
        precondition(restored.editors[1].string == "SQL\n中文" && restored.documents[1].format == .big5)
        precondition(restored.documents[1].bookmarks.lines == [1] && !restored.editors[1].isEditable)
        precondition(restored.editors[1].selectedRange() == NSRange(location: 4, length: 2))
        precondition(restored.editors[2].string == "notes" && scratch.string == "keep")
        restored.editors[2].insertText("local ", replacementRange: NSRange(location: 0, length: 0))
        _ = try load(url, into: restored)
        precondition(restored.documents.count == 3 && restored.editors[2].string == "local notes")
        restored.editors[2].undoManager?.undo()
        precondition(restored.editors[2].string == "notes")
        try Data("changed".utf8).write(to: moved.appendingPathComponent(sql.lastPathComponent))
        let changed = makeApp()
        _ = try load(url, into: changed)
        precondition(changed.documents[1].format == .utf8 && changed.documents[1].bookmarks.lines.isEmpty)
        let windows = moved.appendingPathComponent("win.xml")
        try fm.createDirectory(at: moved.appendingPathComponent("src"), withIntermediateDirectories: true)
        try Data("a\nb".utf8).write(to: moved.appendingPathComponent("src/sub.txt"))
        let sample = #"""
        <NotepadPlus><Session activeView="1"><mainView activeIndex="0">
        <File filename="note.txt"/><File filename="C:\not-here.txt"/>
        </mainView><subView activeIndex="0"><File filename="src\sub.txt" userReadOnly="yes" lang="SQL">
        <Mark line="1"/></File></subView></Session></NotepadPlus>
        """#
        try Data(sample.utf8).write(to: windows)
        let imported = makeApp()
        let missing = try load(windows, into: imported)
        precondition(missing == 1 && imported.current == 2 && imported.documents[2].language == .sql)
        precondition(imported.documents[2].bookmarks.lines == [1] && !imported.editors[2].isEditable)
        let cancelled = makeApp()
        cancelled.loadManualSession(url) { _ in fatalError("Cancelled request completed") }
        cancelled.cancelOpening(nil)
        cancelled.openFiles([moved.appendingPathComponent("note.txt")])
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        precondition(cancelled.documents.count == 2 && cancelled.editors[1].string == "notes")
        for invalid in ["<broken/>", "<!DOCTYPE NotepadPlus><NotepadPlus><Session/></NotepadPlus>"] {
            try Data(invalid.utf8).write(to: windows)
            do { _ = try load(windows, into: imported); fatalError("Invalid session accepted") } catch {}
            precondition(imported.documents.count == 3)
        }
    }
}
