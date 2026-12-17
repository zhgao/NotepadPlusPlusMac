import AppKit

extension SQLTextView {
    struct Composition {
        let original: String
        let selections: [MultiSelection.Selection]
        let primary: NSRange
        let replaced: NSAttributedString
        var preview: String
    }

    var committedString: String { composition?.original ?? string }
    var savedSelections: SavedSelections? { SavedSelections(composition?.selections ?? multipleSelections) }
    var committedSelection: NSRange { composition?.primary ?? selectedRange() }

    // AppKit owns the marked run at the primary caret. Keep transient replacements
    // out of the document's undo stack until a candidate is accepted.
    func withPreviewUpdate(_ action: () -> Void) {
        updatingPreview = true
        undoManager?.disableUndoRegistration()
        defer {
            undoManager?.enableUndoRegistration()
            updatingPreview = false
        }
        action()
    }

    func beginComposition() {
        guard let storage = textStorage else { return }
        let selections = editingSelections
        let primary = selectedRange()
        composition = Composition(original: string, selections: selections, primary: primary,
                                  replaced: storage.attributedSubstring(from: primary), preview: string)
        multipleSelections = nil
        onCompositionChanged?(true)
    }

    func finishComposition(_ candidate: String?) {
        guard let state = composition, !updatingPreview else { return }
        let marked = markedRange()
        composition = nil
        defer { onCompositionChanged?(false) }
        let valid = marked.location == state.primary.location && NSMaxRange(marked) <= (string as NSString).length &&
            string.utf16.elementsEqual(state.preview.utf16)
        withPreviewUpdate {
            endNativeMark()
            if valid { textStorage?.replaceCharacters(in: marked, with: state.replaced) }
        }
        guard valid, string.utf16.elementsEqual(state.original.utf16) else { return }
        setEditingSelections(state.selections)
        if let candidate, !candidate.isEmpty, isEditable {
            insertText(candidate, replacementRange: NSRange(location: NSNotFound, length: 0))
        }
    }

    func acceptsCompositionRange(_ range: NSRange) -> Bool {
        range.location == NSNotFound || range == selectedRange() || range == markedRange() || range == composition?.primary
    }
}
