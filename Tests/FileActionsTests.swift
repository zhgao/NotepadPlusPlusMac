import AppKit

@main struct FileActionsTests {
    static func main() throws {
        _ = NSApplication.shared
        let fm = FileManager.default
        let suite = "notemac.actions." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        let root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(suite, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer {
            try? fm.removeItem(at: root)
            defaults.removePersistentDomain(forName: suite)
        }
        let app = App()
        app.sessionDirectoryOverride = root
        app.sessionPersistenceEnabled = false
        app.recentFilesStore = RecentFilesStore(defaults: defaults)
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 450),
                              styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs
        app.tabs.delegate = app
        app.newDocument(nil)
        app.makeMenu()
        let menu = NSApp.mainMenu!.items.compactMap(\.submenu).first { $0.title == "文件" }!
        let rename = menu.item(withTitle: "重命名…")!
        let reveal = menu.item(withTitle: "在 Finder 中显示")!
        precondition(!app.validateMenuItem(rename) && !app.validateMenuItem(reveal))
        precondition(app.validateMenuItem(menu.item(withTitle: "另存副本…")!))
        var errors = 0
        app.reportSaveError = { _ in errors += 1 }
        let copy = root.appendingPathComponent("copy.txt")
        app.editors[0].insertText("draft", replacementRange: NSRange(location: 0, length: 0))
        precondition(app.save(0, forcePanel: false, copyTo: copy))
        precondition(app.documents[0].dirty && app.documents[0].url == nil)
        precondition((try? Data(contentsOf: copy)) == Data("draft".utf8))
        let url = root.appendingPathComponent("原名.sql")
        let bytes = Data([0xef,0xbb,0xbf]) + Data("SELECT 1\r\n".utf8)
        try bytes.write(to: url)
        app.openFiles([url])
        let doc = app.documents[1], editor = app.editors[1]
        precondition(app.validateMenuItem(rename) && app.validateMenuItem(reveal))
        editor.insertText("2", replacementRange: NSRange(location: 7, length: 1))
        doc.bookmarks.add(lines: [0])
        let selection = editor.selectedRange()
        let link = root.appendingPathComponent("link")
        try fm.createSymbolicLink(at: link, withDestinationURL: url)
        let hard = root.appendingPathComponent("hard")
        try fm.linkItem(at: url, to: hard)
        for target in [url, link, hard] { precondition(!app.save(1, forcePanel: false, copyTo: target)) }
        precondition(errors == 3)
        precondition(app.save(1, forcePanel: false, copyTo: copy))
        let edited = Data([0xef,0xbb,0xbf]) + Data("SELECT 2\r\n".utf8)
        precondition((try? Data(contentsOf: copy)) == edited)
        precondition(doc.dirty && doc.diskSnapshot == bytes && doc.url == url)
        let version = try FileSaveSafety.version(at: url)
        for name in ["", "..", "../outside", "copy.txt"] {
            do { try app.rename(doc, from: url, version: version, to: name); fatalError("Unsafe rename") } catch {}
        }
        precondition((try? Data(contentsOf: copy)) == edited)
        let next = root.appendingPathComponent("新 名.sql")
        func runRenameDialog(buttonTitle: String) {
            func views(_ root: NSView) -> [NSView] { [root] + root.subviews.flatMap(views) }
            let deadline = Date().addingTimeInterval(5)
            var clicked = false
            let timer = Timer(timeInterval: 0.05, repeats: true) { timer in
                precondition(Date() < deadline, "Missing rename dialog")
                guard let content = NSApp.modalWindow?.contentView else { return }
                let controls = views(content)
                guard let field = controls.compactMap({ $0 as? NSTextField }).first(where: { $0.isEditable }),
                      let button = controls.compactMap({ $0 as? NSButton }).first(where: { $0.title == buttonTitle }) else { return }
                precondition(field.stringValue == url.lastPathComponent)
                field.stringValue = next.lastPathComponent
                timer.invalidate()
                clicked = true
                button.performClick(nil)
            }
            RunLoop.main.add(timer, forMode: .modalPanel)
            menu.performActionForItem(at: menu.index(of: rename))
            timer.invalidate()
            precondition(clicked)
        }
        runRenameDialog(buttonTitle: "取消")
        precondition(doc.url == url && !fm.fileExists(atPath: next.path))
        runRenameDialog(buttonTitle: "重命名")
        precondition(!fm.fileExists(atPath: url.path) && (try? Data(contentsOf: next)) == bytes)
        precondition(doc.dirty && doc.url == next && doc.diskTargetURL == next && doc.diskSnapshot == bytes)
        precondition(doc.bookmarks.lines == [0] && editor.selectedRange() == selection)
        precondition(app.recentFilesStore?.paths == [next.path])
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        for (title, expected) in [("复制完整路径", next.path), ("复制文件名", next.lastPathComponent), ("复制所在文件夹路径", root.path)] {
            let item = menu.item(withTitle: title)!
            precondition(app.validateMenuItem(item))
            app.copyFileInfo(item, to: board)
            precondition(board.string(forType: .string) == expected)
        }
        editor.undoManager?.undo()
        precondition(editor.string == "SELECT 1\r\n")
        editor.undoManager?.redo()
        precondition(app.save(1, forcePanel: false))
        precondition((try? Data(contentsOf: next)) == edited)
        let before = try FileSaveSafety.version(at: next)
        try bytes.write(to: next, options: .atomic)
        for stale in [before, try FileSaveSafety.version(at: next)] {
            do { try app.rename(doc, from: next, version: stale, to: "unexpected"); fatalError("External edit ignored") } catch {}
        }
        precondition(doc.url == next && (try? Data(contentsOf: next)) == bytes)
    }
}
