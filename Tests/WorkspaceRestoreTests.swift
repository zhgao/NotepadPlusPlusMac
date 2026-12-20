import AppKit

@main struct Tests {
    static func wait(_ label: String, until condition: () -> Bool) {
        let end = Date().addingTimeInterval(8)
        while !condition() && Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
        precondition(condition(), label)
    }

    static func main() throws {
        let args = CommandLine.arguments
        if args.count == 1 {
            let suite = "WorkspaceRestore." + UUID().uuidString
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
            try FileManager.default.createDirectory(at: root.appendingPathComponent("甲/乙/丙"), withIntermediateDirectories: true)
            defer {
                UserDefaults(suiteName: suite)!.removePersistentDomain(forName: suite)
                try? FileManager.default.removeItem(at: root)
            }
            for phase in ["save", "restore", "collapsed"] {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: args[0])
                process.arguments = [phase, suite, root.path]
                try process.run()
                process.waitUntilExit()
                precondition(process.terminationStatus == 0, phase)
            }
            print("Workspace expansion, overlapping roots, hidden launch, width and collapse survived restart")
            return
        }
        let defaults = UserDefaults(suiteName: args[2])!
        let root = URL(fileURLWithPath: args[3], isDirectory: true)
        let application = NSApplication.shared
        let app = App(viewPreferences: defaults)
        application.delegate = app
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 680),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        app.window.contentView = app.makeWorkspaceBody()
        app.newDocument(nil)
        app.window.makeKeyAndOrderFront(nil)
        let sidebar = app.workspaceSidebar!, tree = sidebar.outline
        if args[1] == "save" {
            app.addWorkspaceFolders([root, root.appendingPathComponent("甲", isDirectory: true)])
            wait("initial layout") { sidebar.view.frame.width >= 200 && sidebar.roots[0].children != nil }
            tree.collapseItem(sidebar.roots[1])
            var node = sidebar.roots[0]
            for _ in 0..<2 {
                wait("nested directory") { node.children?.first != nil }
                node = node.children!.first!
                tree.expandItem(node)
            }
            app.workspaceSplit!.splitView.setPosition(326, ofDividerAt: 0)
            wait("save width") { abs(defaults.double(forKey: "workspaceSidebarWidth") - 326) <= 1 }
            app.setWorkspaceVisible(false)
        } else if args[1] == "restore" {
            precondition(!sidebar.active && sidebar.roots.allSatisfy { $0.children == nil })
            app.setWorkspaceVisible(true)
            wait("nested restore") { sidebar.roots[0].children?.first?.children?.first?.children?.first?.name == "丙" }
            precondition(!tree.isItemExpanded(sidebar.roots[1]) && tree.numberOfRows == 5)
            wait("restore width") { abs(sidebar.view.frame.width - 326) <= 1 }
            sidebar.collapseAll(nil)
            tree.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
            sidebar.removeRoot(nil)
        } else {
            wait("visible launch") { sidebar.active && sidebar.roots.first?.children != nil }
            precondition(sidebar.roots.count == 1 && !tree.isItemExpanded(sidebar.roots[0]))
            precondition(defaults.dictionary(forKey: "workspaceExpandedFolders")?.count == 1)
            wait("visible width") { abs(sidebar.view.frame.width - 326) <= 1 }
        }
        precondition(defaults.synchronize())
    }
}
