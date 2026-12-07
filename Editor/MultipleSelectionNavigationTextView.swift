import AppKit

extension SQLTextView {
    func moveMultiple(_ movement: MultiSelection.Movement, extend: Bool = false) {
        guard let selections = multipleSelections, let storage = textStorage else { return }
        guard !extend || !selections.contains(where: { $0.prefix > 0 || $0.suffix > 0 }) else {
            onMultipleStatus?("虚拟空白或制表符片段暂不支持 Shift 扩展，可先按 Esc 退出列选区")
            return
        }
        let settings = multiIndentation?() ?? IndentationSettings()
        if let moved = MultiSelection.moving(string, selections: selections, movement: movement, extend: extend, tabWidth: settings.width, metrics: multiMetrics?(), wordBoundary: { position, backwards in storage.nextWord(from: position, forward: !backwards) }) {
            setEditingSelections(moved)
            if let first = moved.first { scrollRangeToVisible(first.range) }
        }
    }
    func deleteMultipleWords(backwards: Bool) {
        guard isEditable, let selections = multipleSelections, let storage = textStorage else { return }
        guard let plan = MultiSelection.deletingWords(string, selections: selections, backwards: backwards, wordBoundary: { position, backwards in storage.nextWord(from: position, forward: !backwards) }) else {
            onMultipleStatus?("展开后的删除范围冲突，未更改文本；可调整选区后重试")
            return
        }
        applyMultiple(plan, beforeSelections: selections)
    }
}


extension SQLTextView {
    func deleteMultipleToLineBoundary(backwards: Bool, style: MultiSelection.LineDeletionStyle = .macOS) {
        guard isEditable else { return }
        let selections = editingSelections
        guard let plan = MultiSelection.deletingToLineBoundary(string, selections: selections, backwards: backwards, style: style, tabWidth: multiIndentation?().width ?? 4, metrics: multiMetrics?()) else {
            onMultipleStatus?("展开后的删除范围冲突，未更改文本；可调整选区后重试")
            return
        }
        applyMultiple(plan, beforeSelections: selections)
    }
}

extension App {
    @objc func deleteToLineStart(_ sender: Any?) { deleteToLineBoundary(backwards: true) }
    @objc func deleteToLineEnd(_ sender: Any?) { deleteToLineBoundary(backwards: false) }
    private func deleteToLineBoundary(backwards: Bool) {
        guard editors.indices.contains(current), let editor = editors[current] as? SQLTextView else { return }
        editor.deleteMultipleToLineBoundary(backwards: backwards, style: .windows)
    }
}
