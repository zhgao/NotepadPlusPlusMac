import AppKit

@main struct Tests {
    static func wait(_ label: String, _ condition: () -> Bool) {
        let end = Date().addingTimeInterval(20)
        while !condition() && Date() < end { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.005)) }
        precondition(condition(), label)
    }

    static func main() throws {
        _ = NSApplication.shared
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let first = root.appendingPathComponent("第一")
        let second = root.appendingPathComponent("第二")
        for path in ["a/b/c", ".hidden/d"] {
            try fm.createDirectory(at: first.appendingPathComponent(path), withIntermediateDirectories: true)
        }
        try fm.createSymbolicLink(at: first.appendingPathComponent("a/loop"), withDestinationURL: first)
        try fm.createDirectory(at: second.appendingPathComponent("nested"), withIntermediateDirectories: true)
        let sidebar = WorkspaceSidebar(monitoring: false)
        let tree = sidebar.outline
        var snapshots = 0
        sidebar.onExpansionChanged = { _ in snapshots += 1 }
        sidebar.setRoots([first, second])
        sidebar.setActive(true)
        let menu = tree.menu!
        sidebar.menuNeedsUpdate(menu)
        let expand = menu.items.first { $0.title == "展开全部" }!
        precondition(NSApp.sendAction(expand.action!, to: expand.target, from: menu))
        wait("initial loads") { !sidebar.expanding }
        let folders = sidebar.allNodes.filter { $0.kind == .folder }
        precondition(folders.count == 6 && folders.allSatisfy { tree.isItemExpanded($0) })
        precondition(sidebar.allNodes.filter { $0.kind == .symbolicLink }.count == 1)
        precondition(snapshots == 1)
        sidebar.collapseAll(nil)
        sidebar.toggleExpandAll(nil)
        sidebar.toggleExpandAll(nil)
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        precondition(!sidebar.expanding && !tree.isItemExpanded(sidebar.roots[1]))
        sidebar.setShowHidden(true)
        sidebar.toggleExpandAll(nil)
        wait("hidden") { !sidebar.expanding }
        precondition(sidebar.allNodes.contains { $0.name == "d" && tree.isItemExpanded($0) })

        let wide = root.appendingPathComponent("wide")
        for i in 0..<260 {
            try fm.createDirectory(at: wide.appendingPathComponent("f\(i)"), withIntermediateDirectories: true)
        }
        sidebar.setRoots([wide])
        wait("wide root") { sidebar.roots[0].children?.count == 260 }
        sidebar.toggleExpandAll(nil)
        var receivedEvent = false
        DispatchQueue.main.async { receivedEvent = sidebar.expanding }
        wait("pause") { !sidebar.expanding }
        precondition(receivedEvent && sidebar.expandButton.title == "继续展开")
        precondition(sidebar.allNodes.filter { tree.isItemExpanded($0) }.count == 256)
        sidebar.toggleExpandAll(nil)
        wait("resume") { !sidebar.expanding }
        precondition(sidebar.allNodes.allSatisfy { tree.isItemExpanded($0) })

        let beforeCollapse = snapshots
        sidebar.collapseAll(nil)
        precondition(tree.numberOfRows == 1 && snapshots == beforeCollapse + 1)
        sidebar.toggleExpandAll(nil)
        sidebar.collapseAll(nil)
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        precondition(!sidebar.expanding && tree.numberOfRows == 1)

        let big = root.appendingPathComponent("big/child")
        try fm.createDirectory(at: big, withIntermediateDirectories: true)
        for i in 0...2000 { try Data().write(to: big.appendingPathComponent("\(i)")) }
        sidebar.setRoots([big.deletingLastPathComponent()])
        wait("large parent") { sidebar.roots[0].children?.first != nil }
        let child = sidebar.roots[0].children!.first!
        sidebar.toggleExpandAll(nil)
        wait("read starts") { child.loading }
        sidebar.toggleExpandAll(nil)
        precondition(!child.loading && !sidebar.expanding)
        sidebar.toggleExpandAll(nil)
        wait("skip oversized") { !sidebar.expanding }
        precondition(sidebar.message.stringValue.contains("跳过 1") && child.children == nil)
        tree.expandItem(child)
        wait("manual load") { child.children?.count == 2001 }
        sidebar.collapseAll(nil)
        sidebar.toggleExpandAll(nil)
        sidebar.setActive(false)
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        precondition(!sidebar.expanding && !tree.isItemExpanded(child))
        print("Expand all, cancellation, batch continuation, link loops and oversized fallback passed")
    }
}
