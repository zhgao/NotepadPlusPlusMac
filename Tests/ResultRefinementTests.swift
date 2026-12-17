import AppKit

@main struct ResultRefinementTests {
    static func wait(_ done: () -> Bool) {
        let deadline = Date().addingTimeInterval(6)
        while !done() && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        precondition(done())
    }
    static func main() throws {
        _ = NSApplication.shared
        let source = "id id 🙂" + String(repeating: "长", count: 500) + " Cat cat cats\r\nCAT\r另行"
        let id = UUID(), doc = BufferSearch.Document(id: id, title: "文档", text: source)
        let parent = try BufferSearch.search([doc], query: "id", options: SearchOptions(), cancellation: SearchCancellation()).hits
        precondition(parent.count == 2 && !parent[0].preview.contains("Cat"))
        let query = ResultQuery(term: "c.t", options: SearchOptions(regex: true, wholeWord: true), linesOnly: true)
        var loads = 0
        let report = try query.search(parent, load: { _ in loads += 1; return source }, token: SearchCancellation())
        precondition(loads == 1 && report.hits.count == 2)
        precondition(report.hits[0].range == (source as NSString).range(of: "Cat") && report.hits[1].line == 1)
        let limited = try query.search(parent, load: { _ in source }, token: SearchCancellation(), limit: 1)
        precondition(limited.truncated && limited.hits.count == 1)
        let stale = try query.search(parent, load: { _ in source + "!" }, token: SearchCancellation())
        precondition(stale.skipped == 1 && stale.hits.isEmpty)
        let cancelled = SearchCancellation()
        cancelled.cancel()
        let none = try query.search(parent, load: { _ in fatalError() }, token: cancelled)
        precondition(none.hits.isEmpty)
        let other = BufferSearch.Document(id: UUID(), title: "无关", text: "CAT")
        var selected: BufferSearch.Hit?
        let panel = BufferSearchResultsPanel(documents: { [doc, other] }, navigate: { hit, _, done in selected = hit; done(true) })
        panel.search(query: "id", options: SearchOptions())
        func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
        func controls(_ name: String) -> [NSView] { descendants(NSApp.windows.first { $0.title == name }!.contentView!) }
        var views = controls("查找结果（打开文档）")
        func button(_ title: String) -> NSButton { views.compactMap { $0 as? NSButton }.last { $0.title == title }! }
        func field() -> NSTextField { views.compactMap { $0 as? NSTextField }.first { $0.identifier?.rawValue == "resultQuery" }! }
        let table = views.compactMap { $0 as? NSTableView }.first!
        wait { table.numberOfRows == 2 }
        button("仅命中行").performClick(nil)
        button("全词").performClick(nil)
        field().stringValue = "cat"
        button("结果内查找").performClick(nil)
        wait { table.numberOfRows == 3 }
        table.selectRowIndexes(IndexSet(integer: 2), byExtendingSelection: false)
        button("定位选中结果").performClick(nil)
        precondition(selected?.documentID == id && selected?.line == 2 && selected?.range == (source as NSString).range(of: "CAT"))
        button("仅命中行").performClick(nil)
        button("区分大小写").performClick(nil)
        button("结果内查找").performClick(nil)
        wait { table.numberOfRows == 1 }
        button("正则").performClick(nil)
        field().stringValue = "("
        button("结果内查找").performClick(nil)
        wait { button("结果内查找").isEnabled }
        precondition(table.numberOfRows == 1)
        button("返回上层").performClick(nil)
        precondition(table.numberOfRows == 3)
        button("返回上层").performClick(nil)
        precondition(table.numberOfRows == 2 && !button("返回上层").isEnabled)
        field().stringValue = "cat"
        button("结果内查找").performClick(nil)
        button("清空结果").performClick(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        precondition(table.numberOfRows == 0 && !button("返回上层").isEnabled)

        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("sample.sql")
        try Data(source.utf8).write(to: file)
        var fileHit: FileSearchHit?
        let files = FilesSearchPanel { fileHit = $0 }
        files.setDirectory(root)
        files.show()
        views = controls("在文件夹中查找")
        let fileTable = views.compactMap { $0 as? NSTableView }.first!
        views.compactMap { $0 as? NSComboBox }.first!.stringValue = "id"
        button("查找全部").performClick(nil)
        wait { fileTable.numberOfRows == 2 }
        field().stringValue = "Cat"
        button("区分大小写").performClick(nil)
        button("结果内查找").performClick(nil)
        wait { fileTable.numberOfRows == 1 }
        fileTable.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        precondition(NSApp.sendAction(fileTable.doubleAction!, to: fileTable.target, from: fileTable))
        precondition(fileHit?.range == (source as NSString).range(of: "Cat"))
        try Data("changed Cat".utf8).write(to: file)
        button("结果内查找").performClick(nil)
        wait { fileTable.numberOfRows == 0 }
        button("返回上层").performClick(nil)
        precondition(fileTable.numberOfRows == 1)
        withExtendedLifetime((panel, files)) {}
    }
}
