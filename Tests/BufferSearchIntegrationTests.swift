import AppKit
@main struct Tests {
    static func wait(_ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(5)
        while !condition() && Date() < deadline { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
        precondition(condition(), "Search operation did not complete")
    }
    static func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap { descendants($0) } }
    static func main() throws {
        _ = NSApplication.shared
        let app = App()
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 250), styleMask: [.titled], backing: .buffered, defer: false)
        app.newDocument(nil); app.editors[0].string = "needle one"
        app.newDocument(nil); app.editors[1].string = "needle two"
        let target = app.documents[0], editor = app.editors[0]
        let documents = [BufferSearch.Document(id: target.id, title: "未命名1", text: editor.string), BufferSearch.Document(id: app.documents[1].id, title: "未命名2", text: app.editors[1].string)]
        app.window.contentView = app.tabs
        app.showAdvancedFind(nil)
        let finder = NSApp.windows.first { $0.title == "查找与替换" }!
        let finderViews = descendants(finder.contentView!)
        finderViews.compactMap { $0 as? NSTextField }.first { $0.isEditable }!.stringValue = "needle"
        finderViews.compactMap { $0 as? NSButton }.first { $0.title == "在所有打开文档中查找全部" }!.performClick(nil)
        let window = NSApp.windows.first { $0.title == "查找结果（打开文档）" }!
        let views = descendants(window.contentView!)
        let table = views.compactMap { $0 as? NSTableView }.first!
        func button(_ title: String) -> NSButton { views.compactMap { $0 as? NSButton }.first { $0.title == title }! }
        wait { table.numberOfRows == 2 }
        app.moveDocumentTab(from: 0, to: 1)
        table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        button("定位选中结果").performClick(nil)
        wait { editor.selectedRange() == NSRange(location: 0, length: 6) }
        precondition(app.documents[app.current] === target)
        editor.string = "changed"
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        button("定位选中结果").performClick(nil)
        wait { views.compactMap { $0 as? NSTextField }.contains { $0.stringValue.contains("内容已改变") } }
        precondition(editor.selectedRange() == NSRange(location: 0, length: 0))
        let hit = try BufferSearch.search(documents, query: "needle", options: SearchOptions(), cancellation: SearchCancellation()).hits[1]
        let cancellation = SearchCancellation(); cancellation.cancel()
        var cancelled: Bool?
        app.openBufferSearchHit(hit, cancellation: cancellation) { cancelled = $0 }
        wait { cancelled != nil }
        precondition(cancelled == false)
        button("清空结果").performClick(nil)
        precondition(table.numberOfRows == 0)
        button("重新搜索").performClick(nil)
        wait { table.numberOfRows == 1 }
        app.closeDocuments([0], confirming: { _ in true })
        var closed: Bool?
        app.openBufferSearchHit(hit) { closed = $0 }
        wait { closed != nil }
        precondition(closed == false)
        finderViews.compactMap { $0 as? NSTextField }.first { $0.isEditable }!.stringValue = "changed"
        finderViews.compactMap { $0 as? NSButton }.first { $0.title == "在当前文档中查找全部" }!.performClick(nil)
        wait { table.numberOfRows == 1 }
        precondition(window.title == "查找结果（当前文档）")
        print("Result list, stable tab identity, modified/closed document rejection, navigation cancellation and repeat search passed")
    }
}
