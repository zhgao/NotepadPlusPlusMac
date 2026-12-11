import AppKit
@main struct Tests {
    static func wait(_ condition: () -> Bool) { let end = Date().addingTimeInterval(8); while !condition() && Date() < end { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) }; precondition(condition()) }
    static func main() throws {
        let application = NSApplication.shared, oldDelegate = NSApplication.shared.delegate, oldMenu = NSApplication.shared.mainMenu
        let suite = "WorkspaceIntegration." + UUID().uuidString, defaults: UserDefaults
        defaults = UserDefaults(suiteName: suite)!
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root); application.delegate = oldDelegate; application.mainMenu = oldMenu }
        let file = root.appendingPathComponent("demo.sql"); try Data("SELECT 1".utf8).write(to: file)
        let app = App(viewPreferences: defaults); application.delegate = app
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        app.window.contentView = app.makeWorkspaceBody(); app.newDocument(nil); app.makeMenu(); app.window.makeKeyAndOrderFront(nil)
        precondition(app.workspaceSidebarItem!.isCollapsed)
        app.openDroppedURLs([root, file])
        precondition(!app.workspaceSidebarItem!.isCollapsed && app.workspaceSidebar!.active && app.documents.count == 2)
        precondition(app.editors[1].string == "SELECT 1" && app.documents[1].language == .sql)
        app.editors[1].string = "unsaved"; app.documents[1].dirty = true
        app.workspaceSidebar!.onOpen([file]); precondition(app.documents.count == 2 && app.editors[1].string == "unsaved")
        app.locateFileInWorkspace(nil)
        wait { let tree = app.workspaceSidebar!.outline; return tree.selectedRow >= 0 && (tree.item(atRow: tree.selectedRow) as? WorkspaceNode)?.url == file }
        let viewMenu = application.mainMenu!.items.compactMap(\.submenu).first { $0.title == "视图" }!
        let toggle = viewMenu.items.first { $0.action == #selector(App.toggleWorkspace(_:)) }!
        _ = app.validateMenuItem(toggle); precondition(toggle.state == .on)
        precondition(application.sendAction(toggle.action!, to: nil, from: toggle)); precondition(app.workspaceSidebarItem!.isCollapsed && !app.workspaceSidebar!.active)
        let restored = App(viewPreferences: defaults); restored.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        restored.window.contentView = restored.makeWorkspaceBody(); restored.newDocument(nil)
        precondition(restored.workspaceSidebarItem!.isCollapsed && restored.workspaceSidebar!.roots.compactMap { $0.url?.path } == [root.path])
        app.setWorkspaceVisible(true)
        app.workspaceSidebarItem!.isCollapsed = true
        precondition(!app.workspaceSidebar!.active && !defaults.bool(forKey: "workspaceVisible"), "User-driven collapse must stop directory reads and persist visibility")
        app.workspaceSidebarItem!.isCollapsed = false
        precondition(app.workspaceSidebar!.active && defaults.bool(forKey: "workspaceVisible"))
        app.workspaceSidebar!.hidden.state = .on; app.workspaceSidebar!.changeHidden(nil)
        precondition(defaults.bool(forKey: "workspaceShowHidden"))
        let board = NSPasteboard(name: .init("WorkspaceDrop." + UUID().uuidString)); defer { board.releaseGlobally() }
        board.writeObjects([root as NSURL, file as NSURL]); precondition(DocumentTabView.droppedFileURLs(from: board) == [root, file])
        board.clearContents(); board.setString("file:///tmp/text-only", forType: .string); precondition(DocumentTabView.droppedFileURLs(from: board).isEmpty)
        let editor = app.editors[1] as! SQLTextView; editor.onDropURLs?([file]); precondition(editor.string == "unsaved")
        app.setWorkspaceVisible(false); restored.setWorkspaceVisible(false)
        print("Native split layout, file/folder drops, existing-tab reuse, current-file location, menu state, persisted roots/visibility and literal-text drop safety passed")
    }
}
