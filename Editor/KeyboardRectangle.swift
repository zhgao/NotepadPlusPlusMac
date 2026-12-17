import AppKit

extension App {
    func addRectangleCommands(to menu: NSMenu) {
        for (direction, key) in [("左", NSLeftArrowFunctionKey), ("右", NSRightArrowFunctionKey),
                                 ("上", NSUpArrowFunctionKey), ("下", NSDownArrowFunctionKey)] {
            let item = menu.addItem(withTitle: "向" + direction + "扩展列选区", action: #selector(extendRectangle(_:)),
                                    keyEquivalent: String(UnicodeScalar(key)!))
            item.keyEquivalentModifierMask = [.command, .option, .shift]
            item.tag = key
        }
    }

    @objc func extendRectangle(_ sender: NSMenuItem) {
        guard editors.indices.contains(current), let editor = editors[current] as? SQLTextView,
              editor.canExtendRectangle else { return }
        window.makeFirstResponder(editor)
        editor.extendRectangle(toward: sender.tag)
    }
}

extension SQLTextView {
    var canSortRectangle: Bool {
        guard let selections = multipleSelections, selections.count > 1, canExtendRectangle else { return false }
        guard let metrics = multiMetrics?(), metrics.length == (string as NSString).length else {
            // The background sorter will verify row adjacency when indexing is pending.
            return true
        }
        let first = metrics.lineNumber(at: selections[0].range.location)
        return selections.enumerated().allSatisfy { metrics.lineNumber(at: $0.element.range.location) == first + $0.offset }
    }

    var canExtendRectangle: Bool {
        guard textContainer?.widthTracksTextView != true, !hasMarkedText(), composition == nil else { return false }
        guard let selections = multipleSelections else { return selectedRange().length == 0 }
        guard let columns = selections.first?.columns else { return false }
        return selections.allSatisfy { $0.columns == columns }
    }

    func extendRectangle(toward key: Int) {
        guard canExtendRectangle else { return }
        let text = string as NSString
        let cached = multiMetrics?()
        let metrics = cached?.length == text.length ? cached! : TextMetrics(string)
        let width = multiIndentation?().width ?? 4
        let first = editingSelections[0]
        let start = metrics.lineNumber(at: first.range.location) - 1
        let end = metrics.lineNumber(at: editingSelections.last!.range.location) - 1
        // Never fill gaps between unrelated selections.
        guard end - start + 1 == editingSelections.count else { return }
        let column = first.columns?.lowerBound ?? DisplayColumns.count(
            text.substring(with: NSRange(location: metrics.starts[start], length: first.range.location - metrics.starts[start])),
            tabWidth: width)
        var box = keyboardRectangle ?? (anchorLine: start, anchorColumn: column, line: end,
                                        column: first.columns?.upperBound ?? column)
        switch key {
        case NSLeftArrowFunctionKey: box.column = max(0, box.column - 1)
        case NSRightArrowFunctionKey: box.column += 1
        case NSUpArrowFunctionKey: box.line = max(0, box.line - 1)
        case NSDownArrowFunctionKey: box.line = min(metrics.starts.count - 1, box.line + 1)
        default: return
        }
        guard abs(box.line - box.anchorLine) < 1000 else {
            onMultipleStatus?("列选择暂支持最多 1000 行，请缩小范围")
            return
        }
        let rows = min(box.anchorLine, box.line)...max(box.anchorLine, box.line)
        let columns = min(box.anchorColumn, box.column)..<max(box.anchorColumn, box.column)
        // Resolve only the selected rows using the existing tab and virtual-space rules.
        let selections = rows.map { MultiSelection.Selection(NSRange(location: metrics.starts[$0], length: 0), columns: columns) }
        let firstOffset = metrics.starts[rows.lowerBound]
        let lastOffset = min(text.length, metrics.starts[rows.upperBound] + 1)
        revealFold(NSRange(location: firstOffset, length: lastOffset - firstOffset))
        setEditingSelections(selections)
        guard let resolved = multipleSelections, resolved.count == rows.count else { return }
        keyboardRectangle = box
        let active = resolved[box.line - rows.lowerBound]
        let offset = box.column > box.anchorColumn ? NSMaxRange(active.range) : active.range.location
        scrollRangeToVisible(NSRange(location: offset, length: 0))
    }
}
