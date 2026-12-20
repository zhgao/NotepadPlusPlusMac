import AppKit

@main struct Tests {
    static func wait(_ condition: () -> Bool, line: UInt = #line) {
        let end = Date().addingTimeInterval(8)
        while !condition() && Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
        precondition(condition(), "Timeout at \(line)")
    }
    static func refused(_ action: () throws -> URL?, line: UInt = #line) {
        do { _ = try action(); preconditionFailure("Unexpected success at \(line)") } catch {}
    }
    static func main() throws {
        let application = NSApplication.shared
        let suite = "WorkspaceFile." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { defaults.removePersistentDomain(forName: suite); try? fm.removeItem(at: root) }
        let app = App(viewPreferences: defaults)
        application.delegate = app
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 640),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        app.window.contentView = app.makeWorkspaceBody()
        app.tabs.delegate = app
        app.newDocument(nil)
        app.window.makeKeyAndOrderFront(nil)
        app.addWorkspaceFolders([root])
        let sidebar = app.workspaceSidebar!, tree = sidebar.outline, menu = tree.menu!
        let top = sidebar.roots[0]
        func find(_ name: String) -> WorkspaceNode {
            wait { sidebar.allNodes.contains { $0.name == name } }
            return sidebar.allNodes.first { $0.name == name }!
        }
        func select(_ node: WorkspaceNode) {
            let row = tree.row(forItem: node)
            precondition(row >= 0)
            tree.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            sidebar.menuNeedsUpdate(menu)
        }
        func click(_ command: WorkspaceCommand, button: String, name: String = "") {
            let item = menu.item(withTitle: command.rawValue)!
            precondition(sidebar.validateMenuItem(item))
            let deadline = Date().addingTimeInterval(8)
            let timer = Timer(timeInterval: 0.08, repeats: true) { timer in
                MainActor.assumeIsolated {
                    precondition(Date() < deadline)
                    guard let content = NSApp.modalWindow?.contentView else { return }
                    func views(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }
                    let controls = views(content)
                    if !name.isEmpty { controls.compactMap { $0 as? NSTextField }.first { $0.isEditable }!.stringValue = name }
                    timer.invalidate()
                    controls.compactMap { $0 as? NSButton }.first { $0.title == button }!.performClick(nil)
                }
            }
            RunLoop.main.add(timer, forMode: .modalPanel)
            precondition(NSApp.sendAction(item.action!, to: item.target, from: item))
            precondition(!timer.isValid)
        }
        wait { top.children != nil }
        select(top)
        precondition(menu.item(withTitle: WorkspaceCommand.trash.rawValue) == nil)
        for bad in ["", ".", "..", "../escape", "/tmp", "a/b", "a\0b"] {
            refused { try app.applyWorkspaceCommand(WorkspaceSelection(.file, node: top), name: bad) }
        }
        click(.folder, button: "新建", name: "项目")
        let folder = find("项目")
        select(folder)
        click(.file, button: "新建", name: "草稿.sql")
        let sql = find("草稿.sql")
        wait { app.documents.last?.url?.lastPathComponent == "草稿.sql" }
        let doc = app.documents.last!, editor = app.editors.last!
        editor.insertText("SELECT 1", replacementRange: NSRange(location: 0, length: 0))
        precondition(doc.dirty)
        refused { try app.applyWorkspaceCommand(WorkspaceSelection(.trash, node: sql)) }
        refused { try app.applyWorkspaceCommand(WorkspaceSelection(.trash, node: folder)) }
        refused { try app.applyWorkspaceCommand(WorkspaceSelection(.rename, node: folder), name: "移走") }
        select(sql)
        click(.rename, button: "重命名", name: "改名.sql")
        let renamed = find("改名.sql")
        precondition(doc.dirty && doc.url?.path == renamed.url?.path && editor.string == "SELECT 1")
        precondition((try? Data(contentsOf: renamed.url!)) == Data() && !fm.fileExists(atPath: sql.url!.path))

        let dir = try app.applyWorkspaceCommand(WorkspaceSelection(.folder, node: top), name: "测试")!
        let directory = find("测试")
        let moved = try app.applyWorkspaceCommand(WorkspaceSelection(.rename, node: directory), name: "测试2")!
        precondition(!fm.fileExists(atPath: dir.path))
        let item = find("测试2")
        let file = moved.appendingPathComponent("sample.txt")
        try Data("original".utf8).write(to: file)
        let link = moved.appendingPathComponent("link")
        try fm.createSymbolicLink(at: link, withDestinationURL: root)
        tree.expandItem(item)
        sidebar.refresh(nil)
        let sample = find("sample.txt")
        precondition(!WorkspaceCommand.trash.accepts(find("link")))
        refused { try app.applyWorkspaceCommand(WorkspaceSelection(.file, node: item), name: "sample.txt") }
        refused { try app.applyWorkspaceCommand(WorkspaceSelection(.rename, node: sample), name: "link") }
        precondition((try? Data(contentsOf: file)) == Data("original".utf8))
        let stale = try WorkspaceSelection(.trash, node: sample)
        try Data("changed".utf8).write(to: file, options: .atomic)
        refused { try app.applyWorkspaceCommand(stale) }
        select(sample)
        click(.trash, button: "取消")
        precondition(fm.fileExists(atPath: file.path))
        let trashURL = try app.applyWorkspaceCommand(WorkspaceSelection(.trash, node: sample))!
        precondition(!fm.fileExists(atPath: file.path) && (try? Data(contentsOf: trashURL)) == Data("changed".utf8))
        try fm.moveItem(at: trashURL, to: file)
        sidebar.addFolders([moved])
        refused { try app.applyWorkspaceCommand(WorkspaceSelection(.trash, node: item)) }
        precondition(fm.fileExists(atPath: file.path))
        let other = try app.applyWorkspaceCommand(WorkspaceSelection(.folder, node: top), name: "folder-" + suite)!
        let otherNode = find("folder-" + suite)
        let original = other.appendingPathComponent("old.txt")
        try Data("inside".utf8).write(to: original)
        tree.expandItem(otherNode)
        sidebar.refresh(nil)
        let old = find("old.txt")
        let next = try app.applyWorkspaceCommand(WorkspaceSelection(.rename, node: old), name: "new.txt")!
        precondition((try? Data(contentsOf: next)) == Data("inside".utf8) && !fm.fileExists(atPath: original.path))
        refused { try app.applyWorkspaceCommand(WorkspaceSelection(.folder, node: top), name: "folder-" + suite) }
        let trashedFolder = try app.applyWorkspaceCommand(WorkspaceSelection(.trash, node: otherNode))!
        precondition(!fm.fileExists(atPath: other.path))
        try fm.moveItem(at: trashedFolder, to: other)
        precondition((try? Data(contentsOf: next)) == Data("inside".utf8))
        sidebar.setActive(false)
        print("Workspace menus, draft-safe rename, collisions, stale confirmation and recoverable Trash passed")
    }
}
