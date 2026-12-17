import AppKit

// SQLTextView keeps native single-selection editing; these helpers own additional selections.
extension SQLTextView {
    struct MultiEditRecord {
        let range: NSRange
        let before: String
        let after: String
        let beforeSelections: [MultiSelection.Selection]
        let afterSelections: [MultiSelection.Selection]
        let beforeBookmarks: [UUID: Int]
        let afterBookmarks: [UUID: Int]
        let changes: [MultiSelection.Change]
        let inverse: [MultiSelection.Change]
        let managedBookmarkIDs: Set<UUID>
        let actionName: String
    }
    var editingSelections: [MultiSelection.Selection] { multipleSelections ?? [MultiSelection.Selection(selectedRange())] }
    func setEditingSelections(_ selections: [MultiSelection.Selection]) {
        let resolved = MultiSelection.retargetColumns(string, selections: selections, tabWidth: multiIndentation?().width ?? 4, metrics: multiMetrics?())
        guard let normalized = MultiSelection.normalize(resolved, length: (string as NSString).length), let first = normalized.first else { return }
        guard normalized.count <= 1_000 else { onMultipleStatus?("多选区暂支持最多 1000 处，请缩小范围"); return }
        keyboardRectangle = nil
        columnSelectionAnchor = nil
        updatingMultipleSelections = true
        multipleSelections = normalized.count > 1 || normalized.contains(where: { $0.prefix > 0 || $0.suffix > 0 || $0.columns != nil || $0.anchor != nil || $0.head != nil || $0.preferredColumn != nil }) ? normalized : nil
        setSelectedRange(first.columns == nil ? first.range : NSRange(location: first.range.location, length: 0))
        updatingMultipleSelections = false
        needsDisplay = true
        onMultiSelectionChanged?()
    }
    func clearAdditionalSelections() {
        let selection = editingSelections.first!
        let first = selection.columns?.isEmpty == true ? NSRange(location: selection.range.location, length: 0) : selection.range
        multipleSelections = nil
        setSelectedRange(first)
        needsDisplay = true
        onMultiSelectionChanged?()
    }
    func replaceMultiple(_ values: [String]) {
        guard isEditable, let selections = multipleSelections, let plan = MultiSelection.replacing(string, selections: selections, values: values) else { return }
        applyMultiple(plan, beforeSelections: selections)
    }
    func deleteMultiple(backwards: Bool?) {
        guard isEditable, let selections = multipleSelections, let plan = MultiSelection.deleting(string, selections: selections, backwards: backwards) else { return }
        applyMultiple(plan, beforeSelections: selections)
    }
    @discardableResult func applyMultiple(_ plan: MultiSelection.Plan, beforeSelections: [MultiSelection.Selection], removingBookmarks: Set<UUID> = [], bookmarkUpdates: [UUID: Int] = [:], actionName: String = "多选区编辑") -> Bool {
        guard isEditable else { return false }
        let oldMarks = captureMultiBookmarks?() ?? [:]
        let managed = removingBookmarks.union(bookmarkUpdates.keys).intersection(oldMarks.keys)
        if plan.changes.isEmpty && managed.isEmpty { setEditingSelections(plan.selections); return true }
        let original = string, oldSpan = (original as NSString).substring(with: plan.range)
        breakUndoCoalescing()
        guard performMultipleChange(range: plan.range, replacement: plan.replacement, changes: plan.changes, selections: plan.selections, bookmarks: managed.isEmpty ? nil : bookmarkUpdates, managed: managed) else { return false }
        let record = MultiEditRecord(range: plan.range, before: oldSpan, after: plan.replacement, beforeSelections: beforeSelections, afterSelections: plan.selections, beforeBookmarks: oldMarks, afterBookmarks: captureMultiBookmarks?() ?? [:], changes: plan.changes, inverse: plan.inverse, managedBookmarkIDs: managed, actionName: actionName)
        undoManager?.registerUndo(withTarget: self) { view in view.replayMultiple(record, forwards: false) }
        undoManager?.setActionName(actionName)
        breakUndoCoalescing()
        return true
    }
    private func replayMultiple(_ record: MultiEditRecord, forwards: Bool) {
        guard isEditable else { return }
        let range = NSRange(location: record.range.location, length: forwards ? record.before.utf16.count : record.after.utf16.count)
        guard NSMaxRange(range) <= (string as NSString).length else { return }
        guard performMultipleChange(range: range, replacement: forwards ? record.after : record.before, changes: forwards ? record.changes : record.inverse, selections: forwards ? record.afterSelections : record.beforeSelections, bookmarks: forwards ? record.afterBookmarks : record.beforeBookmarks, managed: record.managedBookmarkIDs) else { return }
        undoManager?.registerUndo(withTarget: self) { view in view.replayMultiple(record, forwards: !forwards) }
        undoManager?.setActionName(record.actionName)
    }
    private func performMultipleChange(range: NSRange, replacement: String, changes: [MultiSelection.Change], selections: [MultiSelection.Selection], bookmarks: [UUID: Int]?, managed: Set<UUID> = []) -> Bool {
        let original = string, liveMarks = captureMultiBookmarks?() ?? [:]
        undoManager?.disableUndoRegistration()
        defer { undoManager?.enableUndoRegistration() }
        updatingMultipleSelections = true
        defer { updatingMultipleSelections = false }
        let textChanged = !(original as NSString).substring(with: range).utf16.elementsEqual(replacement.utf16)
        if textChanged {
            guard shouldChangeText(in: range, replacementString: replacement), let storage = textStorage else { restoreMultiBookmarks?(liveMarks); return false }
            storage.replaceCharacters(in: range, with: replacement)
            didChangeText()
        }
        var forMapping = liveMarks
        if let bookmarks { for id in managed where bookmarks[id] == nil { forMapping.removeValue(forKey: id) } }
        restoreMultiBookmarks?(forMapping)
        if textChanged { remapMultiBookmarks?(original, changes, string) }
        if let bookmarks {
            var mapped = captureMultiBookmarks?() ?? [:]
            for (id, line) in bookmarks where mapped[id] != nil { mapped[id] = line }
            for id in managed { mapped[id] = bookmarks[id] }
            restoreMultiBookmarks?(mapped)
        }
        setEditingSelections(selections)
        if let first = selections.first { scrollRangeToVisible(first.range) }
        return true
    }
    // A rectangle can start inside text and continue beyond the physical EOL.
    // Draw the same trailing cells that rectangular copy pads with spaces.
    func trailingVirtualCells(_ selection: MultiSelection.Selection) -> Int {
        guard let columns = selection.columns, !columns.isEmpty else { return 0 }
        if selection.range.length == 0 { return columns.count }
        let text = string as NSString, end = NSMaxRange(selection.range)
        guard end == text.length || (end < text.length && [10, 13].contains(text.character(at: end))) else { return 0 }
        let start = text.lineRange(for: NSRange(location: selection.range.location, length: 0)).location
        let body = text.substring(with: NSRange(location: start, length: end - start))
        return max(0, columns.upperBound - DisplayColumns.count(body, tabWidth: multiIndentation?().width ?? 4))
    }
    func drawAdditionalSelections() {
        guard let selections = multipleSelections, let layout = layoutManager, let container = textContainer else { return }
        let visibleGlyphs = layout.glyphRange(forBoundingRect: visibleRect.offsetBy(dx: -textContainerOrigin.x, dy: -textContainerOrigin.y), in: container)
        let visibleCharacters = layout.characterRange(forGlyphRange: visibleGlyphs, actualGlyphRange: nil)
        let space = (" " as NSString).size(withAttributes: [.font: font ?? NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)]).width
        func drawCaret(_ rect: NSRect, x: CGFloat) {
            insertionPointColor.setFill()
            if overwriteMode && isEditable {
                NSRect(x: x, y: isFlipped ? rect.maxY - 2 : rect.minY, width: space, height: 2).fill()
            } else {
                NSRect(x: x, y: rect.minY, width: 1.5, height: rect.height).fill()
            }
        }
        for (index, selection) in selections.enumerated() {
            if NSMaxRange(selection.range) < visibleCharacters.location || selection.range.location > NSMaxRange(visibleCharacters) { continue }
            if let columns = selection.columns {
                guard let rect = caretRectangle(at: selection.range.location) else { continue }
                let x = rect.minX + CGFloat(selection.prefix) * space
                if columns.isEmpty { drawCaret(rect, x: x) }
                else {
                    let end = caretRectangle(at: NSMaxRange(selection.range))?.minX ?? x
                    let physical = selection.range.length == 0 ? 0 : max(1, end - CGFloat(selection.suffix) * space - x)
                    let width = physical + CGFloat(trailingVirtualCells(selection)) * space
                    NSColor.selectedTextBackgroundColor.withAlphaComponent(0.35).setFill(); NSRect(x: x, y: rect.minY, width: width, height: rect.height).fill()
                }
            } else if selection.range.length == 0 {
                if index == 0 && selection.prefix == 0 { continue }
                if let rect = caretRectangle(at: selection.range.location) { drawCaret(rect, x: rect.minX + CGFloat(selection.prefix) * space) }
            } else if index > 0 {
                let glyphs = layout.glyphRange(forCharacterRange: selection.range, actualCharacterRange: nil)
                NSColor.selectedTextBackgroundColor.withAlphaComponent(0.35).setFill()
                layout.enumerateEnclosingRects(forGlyphRange: glyphs, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: container) { [self] rect, _ in
                    rect.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y).fill()
                }
            }
        }
    }
    private func caretRectangle(at location: Int) -> NSRect? {
        guard let window else { return nil }
        let screen = firstRect(forCharacterRange: NSRange(location: location, length: 0), actualRange: nil)
        guard screen.height > 0 else { return nil }
        return convert(window.convertFromScreen(screen), from: nil)
    }
    func handleMultipleMouseDown(_ event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command) {
            let point = convert(event.locationInWindow, from: nil), position = characterIndexForInsertion(at: point)
            var selections = editingSelections
            if let index = selections.firstIndex(where: { $0.range.location == position && $0.range.length == 0 }), selections.count > 1 { selections.remove(at: index) }
            else { selections.append(MultiSelection.Selection(NSRange(location: position, length: 0))) }
            window?.makeFirstResponder(self); setEditingSelections(selections)
            return true
        }
        if event.modifierFlags.contains(.option), let window {
            guard textContainer?.widthTracksTextView != true else { onMultipleStatus?("列拖选暂需关闭自动换行；仍可用 ⌘ 单击添加光标"); return true }
            let start = convert(event.locationInWindow, from: nil)
            let text = string as NSString
            let cached = multiMetrics?()
            let metrics = cached?.length == text.length ? cached! : TextMetrics(string)
            let revision = multiRevision?()
            func select(to point: NSPoint) {
                guard multiRevision?() == revision else { onMultipleStatus?("文档已改变，已停止列拖选"); return }
                let first = metrics.lineNumber(at: characterIndexForInsertion(at: start)) - 1
                let last = metrics.lineNumber(at: characterIndexForInsertion(at: point)) - 1
                guard abs(last - first) < 1_000 else { onMultipleStatus?("列选择暂支持最多 1000 行，请缩小范围"); return }
                let space = max(1, (" " as NSString).size(withAttributes: [.font: font ?? NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)]).width)
                let left = min(start.x, point.x), right = max(start.x, point.x)
                let selections = (min(first, last)...max(first, last)).compactMap { line -> MultiSelection.Selection? in
                    let lineStart = metrics.starts[line]
                    var lineEnd = line + 1 < metrics.starts.count ? metrics.starts[line + 1] : text.length
                    while lineEnd > lineStart && (text.character(at: lineEnd - 1) == 10 || text.character(at: lineEnd - 1) == 13) { lineEnd -= 1 }
                    guard let row = caretRectangle(at: lineStart), let endRect = caretRectangle(at: lineEnd) else { return nil }
                    let width = multiIndentation?().width ?? 4
                    func column(at x: CGFloat) -> Int {
                        let hit = characterIndexForInsertion(at: NSPoint(x: x, y: row.midY))
                        let index = min(lineEnd, max(lineStart, hit))
                        let prefix = text.substring(with: NSRange(location: lineStart, length: index - lineStart))
                        let base = DisplayColumns.count(prefix, tabWidth: width)
                        if index == lineEnd && x >= endRect.minX {
                            return base + Int(((x - endRect.minX) / space).rounded())
                        }
                        // AppKit returns either edge of a tab. Resolve its interior using
                        // the actual layout so font fallback and zoom do not shift the hit.
                        let tab: Int
                        if index < lineEnd && text.character(at: index) == 9,
                           let edge = caretRectangle(at: index), x >= edge.minX { tab = index }
                        else if index > lineStart && text.character(at: index - 1) == 9 { tab = index - 1 }
                        else { return base }
                        guard let a = caretRectangle(at: tab), let b = caretRectangle(at: tab + 1),
                              b.minX > a.minX, x >= a.minX, x <= b.minX else { return base }
                        let startColumn = tab == index ? base : DisplayColumns.count(String(prefix.dropLast()), tabWidth: width)
                        let fraction = (x - a.minX) / (b.minX - a.minX)
                        return startColumn + Int((fraction * CGFloat(width - startColumn % width)).rounded())
                    }
                    let a = column(at: left), b = column(at: right)
                    return MultiSelection.Selection(NSRange(location: lineStart, length: 0), columns: min(a, b)..<max(a, b))
                }
                setEditingSelections(selections)
                displayIfNeeded()
            }
            window.makeFirstResponder(self); select(to: start)
            while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
                let point = convert(next.locationInWindow, from: nil); select(to: point)
                if next.type == .leftMouseUp { break }
                autoscroll(with: next)
            }
            return true
        }
        if multipleSelections != nil { clearAdditionalSelections() }
        return false
    }
    func multipleCopyText() -> String? {
        guard let selections = multipleSelections else { return nil }
        let text = string as NSString
        return selections.map { selection in
            if let columns = selection.columns {
                let line = text.lineRange(for: NSRange(location: selection.range.location, length: 0))
                let body = text.substring(with: line).trimmingCharacters(in: .newlines)
                let width = multiIndentation?().width ?? 4
                return DisplayColumns.copy(body, columns: columns, tabWidth: width)
            }
            return text.substring(with: selection.range)
        }.joined(separator: "\n")
    }
}

extension SQLTextView {
    var hasMultipleSelectedText: Bool {
        editingSelections.contains { selection in selection.columns.map { !$0.isEmpty } ?? (selection.range.length > 0) }
    }
    func pasteMultipleText(_ value: String) {
        guard let selections = multipleSelections else { return }
        var lines = LineEnding.convert(value, to: .unix).components(separatedBy: "\n")
        if lines.count == selections.count + 1 && lines.last == "" { lines.removeLast() }
        replaceMultiple(lines.count == selections.count ? lines : Array(repeating: value, count: selections.count))
    }
    func moveMultipleHorizontally(backwards: Bool) {
        moveMultiple(backwards ? .left : .right)
    }
}
