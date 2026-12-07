import AppKit
@main struct Tests {
    static func wait(_ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(5)
        while !condition() && Date() < deadline { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
        precondition(condition(), "Replacement did not complete")
    }
    static func drain() { let end = Date().addingTimeInterval(0.05); while Date() < end { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) } }
    static func main() throws {
        _ = NSApplication.shared
        let app = App()
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs
        app.newDocument(nil); app.newDocument(nil); app.newDocument(nil)
        let first = app.editors[0], second = app.editors[1], locked = app.editors[2]
        first.string = "id=12 id=34"; second.string = "id=77"; locked.string = "id=99"; locked.isEditable = false
        precondition(first.undoManager! !== second.undoManager!)
        let finder = SearchPanel { first }
        finder.replacementDocuments = { app.replacementSnapshots() }
        finder.applyReplacements = { app.applyReplacementPlan($0) }
        var confirmed = false
        finder.confirmReplacements = { plan in precondition(plan.count == 3 && plan.skippedReadOnly == 1); confirmed = true; return true }
        finder.show()
        let window = NSApp.windows.first { $0.title == "查找与替换" }!
        func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap { descendants($0) } }
        let views = descendants(window.contentView!)
        let fields = views.compactMap { $0 as? NSTextField }.filter { $0.isEditable }
        func button(_ title: String) -> NSButton { views.compactMap { $0 as? NSButton }.first { $0.title == title }! }
        fields[0].stringValue = "id=(\\d+)"; fields[1].stringValue = "n:$1"; button("正则表达式").state = .on
        button("在所有打开文档中全部替换…").performClick(nil)
        wait { second.string == "n:77" }
        precondition(confirmed && first.string == "n:12 n:34" && locked.string == "id=99")
        drain()
        first.undoManager!.undo()
        precondition(first.string == "id=12 id=34" && second.string == "n:77")
        second.undoManager!.undo()
        precondition(second.string == "id=77" && first.string == "id=12 id=34")
        first.undoManager!.redo()
        precondition(first.string == "n:12 n:34" && second.string == "id=77")
        first.string = "id=12 id=34"; first.undoManager?.removeAllActions(); second.undoManager?.removeAllActions()
        confirmed = false
        finder.confirmReplacements = { _ in confirmed = true; return false }
        button("在所有打开文档中全部替换…").performClick(nil)
        wait { confirmed }
        precondition(first.string == "id=12 id=34" && second.string == "id=77")
        finder.confirmReplacements = { _ in second.string = "new draft"; confirmed = true; return true }
        confirmed = false
        button("在所有打开文档中全部替换…").performClick(nil)
        wait { confirmed }
        precondition(first.string == "id=12 id=34" && second.string == "new draft")
        finder.confirmReplacements = { _ in preconditionFailure("Cancelled operation asked for confirmation") }
        // Send both actions before returning to the event loop; performClick's animation can
        // otherwise let a fast preparation finish before the cancel action is delivered.
        let prepare = button("在所有打开文档中全部替换…"), cancel = button("取消替换准备")
        NSApp.sendAction(prepare.action!, to: prepare.target, from: prepare)
        NSApp.sendAction(cancel.action!, to: cancel.target, from: cancel)
        drain()
        precondition(first.string == "id=12 id=34" && second.string == "new draft")
        let plan = try BufferReplacement.prepare(app.replacementSnapshots(), query: "id", replacement: "value", options: SearchOptions(), cancellation: SearchCancellation())
        app.moveDocumentTab(from: 0, to: 1)
        if case .applied = app.applyReplacementPlan(plan) {} else { preconditionFailure("Tab reorder invalidated stable document identities") }
        precondition(first.string == "value=12 value=34" && locked.string == "id=99")
        drain()
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("undo-reload-" + UUID().uuidString + ".txt")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("disk version".utf8).write(to: file)
        let index = app.editors.firstIndex(of: second)!
        app.documents[index].url = file
        try app.reloadFromDisk(index)
        precondition(first.undoManager!.canUndo && !second.undoManager!.canUndo)
        first.undoManager!.undo()
        precondition(first.string == "id=12 id=34" && second.string == "disk version")
        print("Confirmed multi-buffer replacement, independent hidden-tab undo/redo, declined/stale/cancelled plans and tab reorder passed")
    }
}
