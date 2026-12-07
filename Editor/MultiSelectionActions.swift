import AppKit

extension App {
    func allowSingleSelectionCommand(_ editor: NSTextView) -> Bool {
        guard (editor as? SQLTextView)?.multipleSelections == nil else {
            status.stringValue = "此命令暂不支持多选区，可按 Esc 保留首个选区后操作"
            return false
        }
        return true
    }
    func unsupportedMultipleAction(_ action: Selector?) -> Bool {
        [#selector(duplicateLines(_:)), #selector(deleteLines(_:)), #selector(moveLinesUp(_:)), #selector(moveLinesDown(_:)), #selector(trimTrailingWhitespace(_:)), #selector(uppercaseSelection(_:)), #selector(lowercaseSelection(_:)), #selector(joinLines(_:)), #selector(performBlankOperation(_:)), #selector(sortLines(_:)), #selector(reverseLineOrder(_:)), #selector(randomizeLineOrder(_:)), #selector(removeDuplicateLines(_:)), #selector(removeConsecutiveDuplicateLines(_:)), #selector(toggleLineComment(_:)), #selector(addLineComment(_:)), #selector(removeLineComment(_:)), #selector(addBlockComment(_:)), #selector(removeBlockComment(_:)), #selector(completeCurrentWord(_:))].contains(action)
    }
    @discardableResult func indentMultipleSelections(remove: Bool, editor target: NSTextView? = nil) -> Bool {
        guard editors.indices.contains(current), let editor = (target ?? editors[current]) as? SQLTextView, let selections = editor.multipleSelections else { return false }
        if let plan = MultiSelection.indent(editor.string, selections: selections, remove: remove, settings: resolvedIndentation(for: editor)) { editor.applyMultiple(plan, beforeSelections: selections) }
        return true
    }
    @objc func clearAdditionalSelections(_ sender: Any?) {
        guard editors.indices.contains(current), let editor = editors[current] as? SQLTextView else { return }
        editor.clearAdditionalSelections()
    }
    @objc func toggleColumnSelection(_ sender: Any?) {
        guard editors.indices.contains(current), let editor = editors[current] as? SQLTextView else { return }
        guard editor.textContainer?.widthTracksTextView != true else { status.stringValue = "列选区暂需关闭自动换行"; return }
        let text = editor.string as NSString, position = editor.selectedRange().location
        guard let anchor = editor.columnSelectionAnchor else {
            editor.columnSelectionAnchor = (editor.string, position)
            status.stringValue = "已记住列选区起点；移动到终点后再次执行，或按 Esc 取消"
            return
        }
        editor.columnSelectionAnchor = nil
        guard editor.string.utf8.elementsEqual(anchor.text.utf8) else { status.stringValue = "文档已改变，请重新选择起点"; return }
        let metrics = TextMetrics(editor.string), width = resolvedIndentation(for: editor).width
        func column(at point: Int) -> Int {
            let start = metrics.starts[metrics.lineNumber(at: point) - 1]
            var result = 0
            for character in text.substring(with: NSRange(location: start, length: point - start)) { result += character == "\t" ? width - result % width : 1 }
            return result
        }
        let first = metrics.lineNumber(at: anchor.position) - 1, last = metrics.lineNumber(at: position) - 1
        guard abs(last - first) < 1_000 else { status.stringValue = "列选择暂支持最多 1000 行，请缩小范围"; return }
        let a = column(at: anchor.position), b = column(at: position)
        editor.setEditingSelections(MultiSelection.rectangle(editor.string, firstLine: min(first, last), lastLine: max(first, last), columns: min(a, b)..<max(a, b), tabWidth: width))
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(editor)
    }
    @objc func addNextSelection(_ sender: Any?) { selectOccurrences(all: false) }
    @objc func selectAllOccurrences(_ sender: Any?) { selectOccurrences(all: true) }
    private func selectOccurrences(all: Bool) {
        guard editors.indices.contains(current), let editor = editors[current] as? SQLTextView,
              let first = editor.editingSelections.first, first.range.length > 0, first.columns == nil else {
            status.stringValue = "请先选中一段文本"
            return
        }
        let text = editor.string as NSString, needle = (editor.string as NSString).substring(with: first.range)
        var selections = all ? [MultiSelection.Selection]() : editor.editingSelections
        let start = all ? 0 : min(text.length, NSMaxRange(selections.last!.range))
        let searchRanges = all ? [NSRange(location: 0, length: text.length)] : [NSRange(location: start, length: text.length - start), NSRange(location: 0, length: start)]
        for scope in searchRanges {
            var position = scope.location
            while position <= NSMaxRange(scope) {
                let found = text.range(of: needle, options: [.literal], range: NSRange(location: position, length: NSMaxRange(scope) - position))
                if found.location == NSNotFound { break }
                if !selections.contains(where: { NSIntersectionRange($0.range, found).length > 0 }) {
                    if selections.count >= 1_000 { status.stringValue = "多选区暂支持最多 1000 处，请缩小范围"; return }
                    selections.append(MultiSelection.Selection(found))
                    if !all { editor.setEditingSelections(selections); window.makeKeyAndOrderFront(nil); window.makeFirstResponder(editor); return }
                }
                position = NSMaxRange(found)
            }
        }
        if all && !selections.isEmpty { editor.setEditingSelections(selections); window.makeKeyAndOrderFront(nil); window.makeFirstResponder(editor) }
        else { status.stringValue = "没有其他相同文本" }
    }
}

extension NSTextView {
    var editingSelectionSnapshot: [MultiSelection.Selection] { (self as? SQLTextView)?.editingSelections ?? [MultiSelection.Selection(selectedRange())] }
}
