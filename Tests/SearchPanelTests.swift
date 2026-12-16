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
        let host = App()
        host.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        host.window.contentView = host.tabs
        host.newDocument(nil)
        let large = host.editors[0]
        let body = String(repeating: "id=12 abc\n", count: 12_000)
        large.string = body
        activeEditor = large
        let nextButton = button("下一个"), previousButton = button("上一个")
        func press(_ b: NSButton) {
            precondition(app.sendAction(b.action!, to: b.target, from: b))
        }
        func waitFor(_ condition: () -> Bool) {
            let deadline = Date().addingTimeInterval(4)
            while Date() < deadline && !condition() { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
            precondition(condition())
        }
        func status(_ text: String) -> Bool {
            views.compactMap { $0 as? NSTextField }.contains { $0.stringValue.contains(text) }
        }
        let first = NSRange(location: 0, length: 2), second = NSRange(location: 10, length: 2)
        large.setSelectedRange(.init(location: 0, length: 0))
        press(nextButton)
        precondition(status("正在搜索当前文档"))
        press(button("取消当前搜索"))
        drain()
        precondition(large.selectedRange().length == 0 && status("当前搜索已取消"))
        press(nextButton)
        waitFor { large.selectedRange() == first }
        precondition(status("找到 12000 处匹配"))
        press(nextButton)
        precondition(large.selectedRange() == second)
        press(previousButton)
        precondition(large.selectedRange() == first)
        large.textStorage!.replaceCharacters(in: first, with: "xx")
        large.setSelectedRange(.init(location: 0, length: 0))
        press(nextButton)
        waitFor { large.selectedRange() == second }
        precondition(status("找到 11999 处匹配"))
        fields[0].stringValue = "abc"
        press(nextButton)
        activeEditor = editor
        waitFor { status("请重新查找") }
        precondition(large.selectedRange() == second)
        activeEditor = large
        press(nextButton)
        large.setSelectedRange(first)
        waitFor { status("请重新查找") }
        precondition(large.selectedRange() == first)
        fields[0].stringValue = "id=(\\d+)"
        fields[1].stringValue = "value:$1"
        button("正则表达式").state = .on
        large.setSelectedRange(NSRange(location: 10, length: 5))
        press(button("替换"))
        fields[1].stringValue = "new"
        waitFor { status("替换内容已改变") }
        precondition(large.string.hasPrefix("xx=12 abc\nid=12"))
        fields[1].stringValue = "value:$1"
        press(button("替换"))
        waitFor { status("已替换 1 处") }
        precondition(large.string.hasPrefix("xx=12 abc\nvalue:12"))
        drain()
        large.undoManager?.undo()
        precondition(large.string.hasPrefix("xx=12 abc\nid=12"))
        let beforeAll = large.string
        press(button("全部替换"))
        press(button("取消当前搜索"))
        drain()
        precondition(large.string == beforeAll)
        press(button("全部替换"))
        large.isEditable = false
        waitFor { status("当前文档无法编辑") }
        precondition(large.string == beforeAll)
        large.isEditable = true
        press(button("全部替换"))
        waitFor { status("已替换 11999 处") }
        precondition(large.string == beforeAll.replacingOccurrences(of: "id=12", with: "value:12"))
        drain()
        large.undoManager?.undo()
        precondition(large.string == beforeAll)
        print("Search panel AppKit tests passed")
    }
}
