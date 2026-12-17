import AppKit

@main struct DocumentListTests {
    static func main() throws {
        let application = NSApplication.shared
        application.setActivationPolicy(.regular)
        let suite = "NoteMac.List." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        let fm = FileManager.default, root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { defaults.removePersistentDomain(forName: suite); try? fm.removeItem(at: root) }
        func makeApp() -> App {
            let app = App(viewPreferences: defaults)
            app.sessionDirectoryOverride = root
            app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 620),
                                  styleMask: [.titled, .resizable], backing: .buffered, defer: false)
            app.tabs.delegate = app
            app.window.contentView = app.makeWorkspaceBody()
            app.newDocument(nil)
            return app
        }
        let app = makeApp()
        application.delegate = app
        app.makeMenu()
        app.window.makeKeyAndOrderFront(nil)
        let list = app.documentList!, table = list.table
        precondition(app.documentListItem!.isCollapsed)
        let menu = application.mainMenu!.items.compactMap(\.submenu).first { $0.title == "视图" }!
        let toggle = menu.item(withTitle: "文档列表")!
        precondition(application.sendAction(toggle.action!, to: app, from: toggle))
        precondition(app.validateMenuItem(toggle) && toggle.state == .on)
        app.setWorkspaceVisible(true)
        app.window.layoutIfNeeded()
        precondition(!app.documentListItem!.isCollapsed && !app.workspaceSidebarItem!.isCollapsed)
        app.newDocument(nil)
        precondition(list.rows.map(\.name) == ["未命名 1", "未命名 2"])
        table.closeRow?(1)
        precondition(list.rows.count == 1)
        let paths = ["乙/同名.sql", "甲/同名.sql", "甲/report10.txt", "乙/report2.txt"]
        let urls = paths.map { root.appendingPathComponent($0) }
        for url in urls {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("SELECT 1".utf8).write(to: url)
        }
        app.openFiles(urls)
        precondition(table.numberOfRows == 5 && table.selectedRow == 4)
        let original = app.documents.map(\.id)
        let target = app.documents[2]
        func filter(_ text: String) {
            list.search.stringValue = text
            list.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: list.search))
        }
        filter("甲/同名.SQL")
        precondition(list.rows.map(\.id) == [target.id])
        precondition(application.sendAction(list.search.action!, to: list.search.target, from: list.search))
        precondition(app.documents[app.current] === target && app.window.firstResponder === app.editors[2])
        filter("")
        let header = table.headerView!.menu!
        for title in ["扩展名", "路径"] {
            let item = header.item(withTitle: title)!
            precondition(application.sendAction(item.action!, to: item.target, from: item))
            precondition(item.state == .on)
        }
        precondition(table.tableColumns.allSatisfy { !$0.isHidden })
        let name = table.tableColumns[0]
        list.tableView(table, didClick: name)
        precondition(list.rows.compactMap(\.url).filter { $0.pathExtension == "txt" } == [urls[3], urls[2]])
        list.tableView(table, didClick: name)
        precondition(list.rows.compactMap(\.url).filter { $0.pathExtension == "txt" } == [urls[2], urls[3]])
        precondition(app.documents.map(\.id) == original && list.rows[table.selectedRow].id == target.id)
        let context = table.context!(list.rows.firstIndex { $0.id == target.id }!)!
        let readOnly = context.item(withTitle: "只读编辑模式")!
        app.moveDocumentTab(from: 2, to: 0)
        app.nextTab(nil)
        precondition(application.sendAction(readOnly.action!, to: readOnly.target, from: readOnly))
        precondition(app.current == 0 && !app.editors[0].isEditable && list.rows[table.selectedRow].readOnly)
        app.toggleReadOnly(nil)
        app.editors[0].insertText("draft", replacementRange: NSRange(location: 0, length: 0))
        precondition(list.rows[table.selectedRow].dirty)
        filter("report")
        table.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
        table.activate?()
        precondition(app.documents[app.current].url == urls[3])
        let closed = table.context!(1)!.item(withTitle: "关闭")!
        table.closeRow?(1)
        precondition(list.rows.count == 1 && app.documents.count == 4)
        _ = application.sendAction(closed.action!, to: app, from: closed)
        precondition(app.documents.count == 4 && app.editors[0].string == "draftSELECT 1")
        filter("not-present")
        precondition(table.numberOfRows == 0)
        table.activate?()
        filter("")
        precondition(table.numberOfRows == 4 && list.rows[table.selectedRow].id == app.documents[app.current].id)
        let restored = makeApp()
        precondition(!restored.documentListItem!.isCollapsed && restored.documentList!.table.tableColumns.allSatisfy { !$0.isHidden })
        app.setDocumentListVisible(false)
        precondition(!defaults.bool(forKey: "documentListVisible") && app.workspaceSidebar!.active)
        let large = (1...10000).map { DocumentList.Entry(id: UUID(), url: nil, number: $0, dirty: false, readOnly: false) }
        list.update(large, current: large.last!.id)
        filter("未命名 10000")
        precondition(list.rows.map(\.id) == [large.last!.id])
    }
}
