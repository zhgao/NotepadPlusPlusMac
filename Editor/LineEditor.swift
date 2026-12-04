import AppKit

enum LineEditor {
    static func apply(_ edit: LineOperations.Edit?, to editor: NSTextView) {
        guard let edit, editor.shouldChangeText(in: edit.range, replacementString: edit.replacement), let storage = editor.textStorage else { return }
        storage.replaceCharacters(in: edit.range, with: edit.replacement); editor.didChangeText()
        editor.setSelectedRange(edit.selection); editor.scrollRangeToVisible(edit.selection)
    }
}
