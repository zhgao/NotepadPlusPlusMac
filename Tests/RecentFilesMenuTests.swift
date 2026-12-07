import AppKit
@main struct Tests {
    static func main() throws {
        let application = NSApplication.shared
        let suite = "notemac.recent-menu.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("recent.sql")
        try Data("SELECT 1".utf8).write(to: file)
        let app = App(viewPreferences: defaults)
        app.recentFilesStore = RecentFilesStore(defaults: defaults)
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 250), styleMask: [.titled], backing: .buffered, defer: false)
        app.newDocument(nil)
        app.makeMenu()
        app.openFiles([file])
        precondition(app.recentFilesStore?.paths == [file.standardizedFileURL.path])
        let fileMenu = application.mainMenu!.items.first { $0.submenu?.title == "文件" }!.submenu!
        let rootItem = fileMenu.items.first { $0.title == "最近打开的文件" }!
        let copied = rootItem.copy() as! NSMenuItem
        let menu = copied.submenu!
        precondition(menu.delegate === app)
        app.menuWillOpen(menu)
        let item = menu.items.first!
        precondition(item.title == file.standardizedFileURL.path)
        let count = app.documents.count
        precondition(application.sendAction(item.action!, to: item.target, from: item))
        precondition(app.documents.count == count && app.recentFilesStore?.paths.count == 1)
        app.clearRecentFileHistory(nil)
        app.menuWillOpen(menu)
        precondition(menu.items.first?.title == "没有最近文件")
        print("Recent files menu copy, open and clear tests passed")
    }
}
