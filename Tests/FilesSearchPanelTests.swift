import AppKit

@main struct Tests {
    static func main() throws {
        let application = NSApplication.shared; application.setActivationPolicy(.regular)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("test.sql"); try Data("one\nSELECT 中文\n".utf8).write(to: file)
        try Data("中文 ignored".utf8).write(to: root.appendingPathComponent("other.txt"))
        let delegate = App(); delegate.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.titled, .closable], backing: .buffered, defer: false); delegate.newDocument(nil)
        let controller = FilesSearchPanel { delegate.openSearchHit($0) }; controller.setDirectory(root); controller.show()
        guard let panel = application.windows.first(where: { $0.title == "在文件夹中查找" }), let rootView = panel.contentView else { fatalError("Search window missing") }
        func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap { descendants($0) } }
        let views = descendants(rootView)
        guard let field = views.compactMap({ $0 as? NSTextField }).first(where: { $0.isEditable }), let button = views.compactMap({ $0 as? NSButton }).first(where: { $0.title == "查找全部" }), let table = views.compactMap({ $0 as? NSTableView }).first else { fatalError("Search controls missing") }
        guard let filter = views.compactMap({ $0 as? NSTextField }).first(where: { $0.identifier?.rawValue == "fileNameFilter" }) else { fatalError("Filter control missing") }
        field.stringValue = "中文"; filter.stringValue = "*.sql"; button.performClick(nil)
        let deadline = Date().addingTimeInterval(5)
        while table.numberOfRows == 0 && Date() < deadline { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
        precondition(table.numberOfRows == 1)
        table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        precondition(application.sendAction(table.doubleAction!, to: table.target, from: table))
        precondition(delegate.documents.count == 2 && delegate.editors[1].selectedRange() == (delegate.editors[1].string as NSString).range(of: "中文"))
        print("Files search panel and navigation passed")
    }
}
