import AppKit
@main struct Tests {
    static func wait(_ condition: () -> Bool) { let end = Date().addingTimeInterval(10); while !condition() && Date() < end { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) }; precondition(condition(), "Workspace read did not finish") }
    static func main() throws {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), nested = root.appendingPathComponent("nested")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = nested.appendingPathComponent("demo.sql")
        try Data("SELECT 1".utf8).write(to: file); try Data("hidden".utf8).write(to: root.appendingPathComponent(".hidden"))
        let sidebar = WorkspaceSidebar(monitoring: false), window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 280, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = sidebar.view; window.makeKeyAndOrderFront(nil)
        sidebar.setActive(true); sidebar.addFolders([root, root])
        precondition(sidebar.roots.count == 1)
        let node = sidebar.roots[0]
        wait { !node.loading && node.children != nil }
        precondition(node.children?.map(\.name) == ["nested"] && sidebar.outline.isItemExpanded(node))
        let child = node.children![0]
        precondition(child.children == nil, "Unexpanded directories must remain lazy")
        sidebar.outline.expandItem(child)
        wait { child.children != nil && !child.loading }
        sidebar.locate(file); wait { sidebar.outline.selectedRow >= 0 && (sidebar.outline.item(atRow: sidebar.outline.selectedRow) as? WorkspaceNode)?.url == file }
        precondition(sidebar.outline.isItemExpanded(child))
        var opened: [URL] = []; sidebar.onOpen = { opened = $0 }; sidebar.activateSelection(nil)
        precondition(opened == [file])
        sidebar.setShowHidden(true); wait { !node.loading && node.children?.contains { $0.name == ".hidden" } == true }
        precondition(node.children?.first(where: { $0.name == "nested" }) === child && sidebar.outline.isItemExpanded(child))
        sidebar.collapseAll(nil); precondition(!sidebar.outline.isItemExpanded(node))
        sidebar.setActive(false); sidebar.setActive(true); wait { !node.loading }
        precondition(!sidebar.outline.isItemExpanded(node))
        sidebar.outline.selectRowIndexes(IndexSet(integer: sidebar.outline.row(forItem: node)), byExtendingSelection: false)
        sidebar.removeRoot(nil); precondition(sidebar.roots.isEmpty && FileManager.default.fileExists(atPath: file.path))
        sidebar.addFolders([root]); let pending = sidebar.roots[0]
        sidebar.outline.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false); sidebar.removeRoot(nil)
        precondition(sidebar.roots.isEmpty && !pending.loading)
        sidebar.setActive(false)
        let monitored = WorkspaceSidebar(), secondWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 280, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        secondWindow.contentView = monitored.view; monitored.setActive(true); monitored.addFolders([root])
        let watched = monitored.roots[0]; wait { watched.children != nil && !watched.loading }
        let added = root.appendingPathComponent("new.txt"); try Data("new".utf8).write(to: added)
        wait { watched.children?.contains { $0.url == added } == true }
        try FileManager.default.removeItem(at: added)
        wait { !watched.loading && watched.children?.contains { $0.url == added } == false }
        monitored.setActive(false)
        print("Lazy native tree, file activation, current-file location, identity-preserving refresh, hiding/collapse, root removal and live create/delete updates passed")
    }
}
