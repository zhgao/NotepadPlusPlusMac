import AppKit

@main struct Tests {
    static func main() throws {
        let accent = "e\u{301}", emoji = "👩🏽‍💻"
        for wide in ["中", "Ａ", "。", "😀", "🇨🇳", emoji, "1️⃣", "❤️", "𠀀"] {
            precondition(DisplayColumns.count(wide, tabWidth: 4) == 2, wide)
            let text = wide + "X"
            let middle = MultiSelection.rectangle(text, firstLine: 0, lastLine: 0, columns: 1..<1, tabWidth: 4)
            precondition(middle[0].range == NSRange(location: 0, length: 0) && middle[0].prefix == 0)
            let partial = MultiSelection.rectangle(text, firstLine: 0, lastLine: 0, columns: 1..<2, tabWidth: 4)
            precondition((text as NSString).substring(with: partial[0].range) == wide)
            let start = MultiSelection.rectangle(text, firstLine: 0, lastLine: 0, columns: 0..<0, tabWidth: 4)
            let right = MultiSelection.moving(text, selections: start, movement: .right, extend: false, tabWidth: 4)!
            precondition(right[0].range.location == wide.utf16.count)
            let left = MultiSelection.moving(text, selections: right, movement: .left, extend: false, tabWidth: 4)!
            precondition(left == start)
        }
        precondition(DisplayColumns.count(accent + "中\tZ", tabWidth: 4) == 5)
        precondition(DisplayColumns.copy("中\tZ", columns: 1..<7, tabWidth: 4) == "中  Z  ")
        precondition(DisplayColumns.copy("中\tZ", columns: 3..<5, tabWidth: 4) == " Z")
        let implicit = "a\n\(accent)x\n\(emoji)y"
        let plan = try ColumnEditor.prepare(implicit, selections: [.init(NSRange(location: 1, length: 0))],
                                            configuration: .text("!"), tabWidth: 4).plan
        precondition((implicit as NSString).replacingCharacters(in: plan.range, with: plan.replacement) == "a!\n!\(accent)x\n!\(emoji)y")

        _ = NSApplication.shared
        let app = App()
        app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        app.window.contentView = app.tabs
        app.newDocument(nil)
        let editor = app.editors[0] as! SQLTextView
        editor.multiIndentation = { IndentationSettings(width: 4) }
        let source = "中X\r\n\(emoji)Y\r\n\(accent)aZ\r\n中\tQ\r\ns"
        editor.string = source
        let selections = MultiSelection.rectangle(source, firstLine: 0, lastLine: 4, columns: 2..<3, tabWidth: 4)
        editor.setEditingSelections(selections)
        precondition(editor.multipleCopyText() == "X\nY\nZ\n \n ")
        editor.insertText("!", replacementRange: NSRange(location: NSNotFound, length: 0))
        precondition(editor.string == "中!\r\n\(emoji)!\r\n\(accent)a!\r\n中! Q\r\ns !")
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        editor.undoManager!.undo()
        precondition(editor.string.utf8.elementsEqual(source.utf8) && editor.editingSelections == selections)
        print("Display column widths, grapheme boundaries, tab fragments, virtual space and undo passed")
    }
}
