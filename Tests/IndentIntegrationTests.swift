import AppKit

@main struct Tests {
    static func main() {
        let application = NSApplication.shared; application.setActivationPolicy(.regular)
        let delegate = App(); delegate.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        delegate.newDocument(nil)
        let editor = delegate.editors[0] as! SQLTextView
        delegate.window.contentView = editor; delegate.window.makeKeyAndOrderFront(nil); delegate.window.makeFirstResponder(editor)
        editor.string = "一\r\ntwo\r\nthree"; editor.setSelectedRange(NSRange(location: 0, length: 8))
        editor.insertTab(nil); precondition(editor.string == "\t一\r\n\ttwo\r\nthree")
        _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        editor.insertBacktab(nil); precondition(editor.string == "一\r\ntwo\r\nthree")
        _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        editor.undoManager?.undo(); precondition(editor.string == "\t一\r\n\ttwo\r\nthree")
        let suite = "notemac.indent-ui.\(UUID().uuidString)", defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        delegate.indentationDefaults = defaults; delegate.documents[0].dirty = false
        let before = editor.string, selected = editor.selectedRange()
        delegate.setIndentationSettings(IndentationSettings(width: 2, useSpaces: true))
        precondition(!delegate.documents[0].dirty && editor.string == before && editor.selectedRange() == selected)
        let style = editor.textStorage?.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        let spaceWidth = (" " as NSString).size(withAttributes: [.font: editor.font!]).width
        precondition(abs((style?.defaultTabInterval ?? 0) - 2 * spaceWidth) < 0.01)
        editor.string = "a\tb"
        let layout = editor.layoutManager!, container = editor.textContainer!
        layout.ensureLayout(for: container)
        let glyph = layout.glyphIndexForCharacter(at: 2), x = layout.location(forGlyphAt: glyph).x
        precondition(abs(x - container.lineFragmentPadding - 2 * spaceWidth) < 1, "Tab width not reflected in actual layout: \(x), padding: \(container.lineFragmentPadding), space: \(spaceWidth)")
        editor.string = "a中"; editor.setSelectedRange(NSRange(location: 2, length: 0)); editor.insertTab(nil)
        precondition(editor.string == "a中  ")
        editor.string = "one\ntwo"; editor.setSelectedRange(NSRange(location: 0, length: 7)); editor.insertTab(nil)
        precondition(editor.string == "  one\n  two")
        editor.insertBacktab(nil); precondition(editor.string == "one\ntwo")
        _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        editor.string = "a\r\nb\nc"; editor.setSelectedRange(NSRange(location: 0, length: 4))
        delegate.joinLines(nil); precondition(editor.string == "a b\nc")
        _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        editor.undoManager?.undo(); precondition(editor.string == "a\r\nb\nc")
        editor.string = "a\nb\nc"; editor.setSelectedRange(NSRange(location: 2, length: 0)); delegate.toggleBookmark(nil)
        precondition(delegate.documents[0].bookmarks.lines == [1])
        editor.setSelectedRange(NSRange(location: 0, length: 0)); editor.insertText("x\n", replacementRange: editor.selectedRange())
        precondition(delegate.documents[0].bookmarks.lines == [2])
        editor.setSelectedRange(NSRange(location: 6, length: 0)); delegate.toggleBookmark(nil)
        _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        editor.undoManager?.undo(); precondition(editor.string == "a\nb\nc" && delegate.documents[0].bookmarks.lines == [1, 2], "Bookmarks must follow undo")
        editor.undoManager?.redo(); precondition(editor.string == "x\na\nb\nc" && delegate.documents[0].bookmarks.lines == [2, 3], "Bookmarks must follow redo")
        delegate.nextBookmark(nil); precondition(editor.selectedRange().location == 4)
        _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        editor.setSelectedRange(NSRange(location: 0, length: 2)); editor.insertText("", replacementRange: editor.selectedRange())
        precondition(delegate.documents[0].bookmarks.lines == [1, 2])
        _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        editor.undoManager?.undo(); precondition(delegate.documents[0].bookmarks.lines == [2, 3])
        delegate.clearBookmarks(nil); precondition(delegate.documents[0].bookmarks.lines.isEmpty)
        editor.string = "  SELECT 1;\r\nnext"
        editor.setSelectedRange(NSRange(location: 11, length: 0))
        editor.undoManager?.removeAllActions()
        editor.insertNewline(nil)
        precondition(editor.string == "  SELECT 1;\r\n  \r\nnext")
        _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        editor.undoManager?.undo()
        precondition(editor.string == "  SELECT 1;\r\nnext")
        editor.string = "head straße中文😀 tail"
        let selectedCase = (editor.string as NSString).range(of: "straße中文😀")
        editor.setSelectedRange(selectedCase)
        editor.undoManager?.removeAllActions()
        delegate.uppercaseSelection(nil)
        precondition(editor.string == "head STRASSE中文😀 tail")
        precondition((editor.string as NSString).substring(with: editor.selectedRange()) == "STRASSE中文😀")
        _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        editor.undoManager?.undo()
        precondition(editor.string == "head straße中文😀 tail")
        delegate.clearBookmarks(nil)
        let priorText = editor.string, priorSelection = editor.selectedRange()
        let priorDirty = delegate.documents[0].dirty
        delegate.invertBookmarks(nil)
        precondition(delegate.documents[0].bookmarks.lines == [0])
        precondition(editor.string == priorText && editor.selectedRange() == priorSelection && delegate.documents[0].dirty == priorDirty)
        delegate.invertBookmarks(nil)
        precondition(delegate.documents[0].bookmarks.lines.isEmpty)
        editor.string = "select value"
        editor.setSelectedRange(NSRange(location: 0, length: 6))
        let dirtyBeforeReadOnly = delegate.documents[0].dirty
        delegate.toggleReadOnly(nil)
        precondition(!editor.isEditable)
        delegate.uppercaseSelection(nil)
        delegate.indentLines(nil)
        delegate.deleteLines(nil)
        editor.insertText("changed", replacementRange: editor.selectedRange())
        precondition(editor.string == "select value" && delegate.documents[0].dirty == dirtyBeforeReadOnly)
        delegate.toggleReadOnly(nil)
        delegate.uppercaseSelection(nil)
        precondition(editor.string == "SELECT value")
        editor.string = "  a  \r\nb\t"
        editor.setSelectedRange(NSRange(location: 4, length: 0))
        editor.undoManager?.removeAllActions()
        delegate.trimTrailingWhitespace(nil)
        precondition(editor.string == "  a\r\nb" && editor.selectedRange().location == 3)
        _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        delegate.undoEditing(nil)
        precondition(editor.string == "  a  \r\nb\t")
        delegate.setLanguageIndentation(IndentationSettings(width: 3, useSpaces: true), for: .python)
        let item = NSMenuItem()
        item.tag = SyntaxLanguage.allCases.firstIndex(of: .python)!
        delegate.setLanguage(item)
        editor.string = "a"
        editor.setSelectedRange(NSRange(location: 1, length: 0))
        editor.insertTab(nil)
        precondition(editor.string == "a  ")
        precondition(IndentationSettings.languageOverride("Python", from: defaults)?.width == 3)
        delegate.setIndentationSettings(IndentationSettings(width: 8, useSpaces: false))
        precondition(delegate.resolvedIndentation(for: editor).width == 3)
        delegate.resetLanguageIndentation(nil)
        precondition(delegate.resolvedIndentation(for: editor).width == 8 && !delegate.resolvedIndentation(for: editor).useSpaces)
        print("Editing operations and language indentation AppKit tests passed")
    }
}
