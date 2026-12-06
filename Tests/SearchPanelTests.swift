import AppKit

@main struct Tests {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 300), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        let editor = NSTextView(frame: window.contentView!.bounds); editor.allowsUndo = true
        window.contentView = editor; window.makeKeyAndOrderFront(nil); window.makeFirstResponder(editor)
        editor.string = "id=12 id=34"
        let secondEditor = NSTextView(frame: .zero); secondEditor.string = "id=77"
        var activeEditor = editor
        let finder = SearchPanel { activeEditor }; finder.show()
        guard let panel = app.windows.first(where: { $0.title == "查找与替换" }), let root = panel.contentView else { fatalError("Search window missing") }
        func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap { descendants($0) } }
        let views = descendants(root)
        let fields = views.compactMap { $0 as? NSTextField }.filter { $0.isEditable }
        precondition(fields.count == 2)
        func button(_ title: String) -> NSButton { guard let b = views.compactMap({ $0 as? NSButton }).first(where: { $0.title == title }) else { fatalError("Missing button: \(title)") }; return b }
        fields[0].stringValue = "id=(\\d+)"; fields[1].stringValue = "value:$1"
        button("正则表达式").state = .on
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        button("下一个").performClick(nil)
        precondition(editor.selectedRange() == NSRange(location: 0, length: 5))
        button("全部替换").performClick(nil)
        precondition(editor.string == "value:12 value:34")
        editor.undoManager?.undo()
        precondition(editor.string == "id=12 id=34", "Replace all must be undoable")
        editor.setSelectedRange(NSRange(location: 0, length: 0)); button("下一个").performClick(nil); button("替换").performClick(nil)
        precondition(editor.string == "value:12 id=34")
        activeEditor = secondEditor; secondEditor.setSelectedRange(NSRange(location: 0, length: 0)); button("下一个").performClick(nil)
        precondition(secondEditor.selectedRange() == NSRange(location: 0, length: 5))
        button("全部替换").performClick(nil); precondition(secondEditor.string == "value:77" && editor.string == "value:12 id=34")
        fields[0].stringValue = "("; button("下一个").performClick(nil)
        precondition(views.compactMap { $0 as? NSTextField }.contains { $0.stringValue.contains("查找失败") })
        fields[0].stringValue = "id"
        button("正则表达式").state = .off
        editor.string = "id first"
        secondEditor.string = "id second"
        var openEditors = [editor, secondEditor]
        finder.allEditors = { openEditors }
        finder.selectEditor = { activeEditor = $0 }
        activeEditor = editor
        editor.setSelectedRange(NSRange(location: 0, length: 2))
        button("跨标签下一个").performClick(nil)
        func drain() {
            let deadline = Date().addingTimeInterval(0.5)
            while Date() < deadline { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
        }
        drain()
        precondition(activeEditor === secondEditor && secondEditor.selectedRange() == NSRange(location: 0, length: 2))
        activeEditor = editor
        button("跨标签下一个").performClick(nil)
        openEditors = [editor]
        drain()
        precondition(activeEditor === editor, "Closed document must not receive a stale search result")
        openEditors = [editor, secondEditor]
        button("跨标签下一个").performClick(nil)
        secondEditor.string = "changed"
        drain()
        precondition(activeEditor === editor, "Modified content must invalidate queued results")
        secondEditor.string = "id second"
        button("跨标签下一个").performClick(nil)
        button("取消跨标签搜索").performClick(nil)
        drain()
        precondition(activeEditor === editor)
        precondition(views.compactMap { $0 as? NSTextField }.contains { $0.stringValue == "跨标签搜索已取消" })
        var marked: Set<Int> = []
        finder.markLines = { target, lines in
            precondition(target === editor)
            marked = lines
        }
        editor.string = "id one\nid two"
        fields[0].stringValue = "id"
        button("匹配行加书签").performClick(nil)
        drain()
        precondition(marked == [0, 1] && editor.string == "id one\nid two")
        print("Search panel AppKit tests passed")
    }
}
