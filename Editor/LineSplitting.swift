import AppKit
import CoreText

enum LineSplitting {
    static func parseEdges(_ input: String) -> [Int]? {
        let parts = input.split { $0.isWhitespace || $0 == "," || $0 == "，" }
        let values = parts.compactMap { Int($0) }
        guard values.count == parts.count, values.allSatisfy({ (1...100000).contains($0) }) else { return nil }
        return values
    }

    static func plan(_ string: String, selection: NSRange, width: CGFloat, font: NSFont,
                     tabInterval: CGFloat, cancelled: () -> Bool = { false }) -> MultiSelection.Plan? {
        let text = string as NSString
        guard width > 0, selection.location >= 0, selection.location <= text.length,
              selection.length >= 0, selection.length <= text.length - selection.location else { return nil }
        let first = text.lineRange(for: NSRange(location: selection.location, length: 0))
        let last = selection.length == 0 ? first : text.lineRange(for: NSRange(location: NSMaxRange(selection) - 1, length: 0))
        let style = NSMutableParagraphStyle()
        style.tabStops = []
        style.defaultTabInterval = tabInterval
        var points = [MultiSelection.Selection](), separators = [String]()
        var start = first.location, lower = selection.location, upper = NSMaxRange(selection)
        while start < NSMaxRange(last) {
            guard !cancelled() else { return nil }
            var end = 0, bodyEnd = 0
            text.getLineStart(nil, end: &end, contentsEnd: &bodyEnd, for: NSRange(location: start, length: 0))
            guard end > start else { return nil }
            let line = text.substring(with: NSRange(location: start, length: bodyEnd - start))
            let separator = AutoIndentation.insertion(in: text, at: start, enabled: false) ?? "\n"
            let attributed = NSAttributedString(string: line, attributes: [.font: font, .paragraphStyle: style])
            let typesetter = CTTypesetterCreateWithAttributedString(attributed)
            var offset = 0
            while offset < attributed.length {
                guard !cancelled() else { return nil }
                let count = CTTypesetterSuggestLineBreak(typesetter, offset, Double(width))
                let proposal = offset + count
                if proposal >= attributed.length { break }
                // An oversized cluster should occupy a line by itself.
                let cluster = text.rangeOfComposedCharacterSequence(at: start + proposal)
                offset = cluster.location > start + offset ? cluster.location - start : NSMaxRange(cluster) - start
                if offset >= attributed.length { break }
                let at = start + offset
                points.append(.init(NSRange(location: at, length: 0)))
                separators.append(separator)
                if at <= selection.location { lower += separator.utf16.count }
                if at < NSMaxRange(selection) || selection.length == 0 && at == selection.location { upper += separator.utf16.count }
            }
            start = end
        }
        guard !cancelled(), let raw = MultiSelection.replacing(string, selections: points, values: separators) else { return nil }
        return .init(range: raw.range, replacement: raw.replacement,
                     selections: [.init(NSRange(location: lower, length: upper - lower))],
                     changes: raw.changes, inverse: raw.inverse)
    }
}

extension SQLTextView {
    var cellWidth: CGFloat {
        (" " as NSString).size(withAttributes: [.font: font ?? NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)]).width
    }
    var splitWidth: CGFloat {
        if let edge = verticalEdges.last { return CGFloat(edge) * cellWidth }
        return max(cellWidth, visibleRect.width - 2 * (textContainerInset.width + (textContainer?.lineFragmentPadding ?? 0)))
    }
    func drawVerticalEdges(_ rect: NSRect) {
        guard !verticalEdges.isEmpty else { return }
        let start = textContainerOrigin.x + (textContainer?.lineFragmentPadding ?? 0)
        let cell = cellWidth
        NSColor.separatorColor.setFill()
        for column in Set(verticalEdges) {
            let x = (start + CGFloat(column) * cell).rounded()
            if x >= rect.minX && x < rect.maxX { NSRect(x: x, y: rect.minY, width: 1, height: rect.height).fill() }
        }
    }
}

extension App {
    @objc func configureVerticalEdges(_ sender: Any?) {
        let alert = NSAlert()
        alert.messageText = "设置列边界"
        alert.informativeText = "用空格分隔列号，例如 80 120。拆分行使用最后一项，留空则按窗口宽度拆分。"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        field.stringValue = verticalEdges.map(String.init).joined(separator: " ")
        field.setAccessibilityLabel("列边界")
        alert.accessoryView = field
        alert.addButton(withTitle: "确定")
        alert.addButton(withTitle: "取消")
        alert.window.initialFirstResponder = field
        while alert.runModal() == .alertFirstButtonReturn {
            if let edges = LineSplitting.parseEdges(field.stringValue) {
                setVerticalEdges(edges)
                return
            }
            alert.informativeText = "请输入 1 到 100000 之间的整数，用空格分隔。"
        }
    }

    @objc func splitLines(_ sender: Any?) {
        guard editors.indices.contains(current), let view = editors[current] as? SQLTextView,
              view.isEditable, view.multipleSelections == nil, !view.hasMarkedText(), let font = view.font else { return }
        let snapshot = view.string, selection = view.selectedRange(), width = view.splitWidth
        let revision = view.multiRevision?(), tabs = resolvedIndentation(for: view).width
        let tabInterval = view.cellWidth * CGFloat(tabs)
        splitCancellation?.cancel()
        let token = SearchCancellation()
        splitCancellation = token
        status.stringValue = "正在拆分行…"
        splitWorker.submit(after: 0) { [weak self, weak view] in
            let plan = LineSplitting.plan(snapshot, selection: selection, width: width, font: font,
                                          tabInterval: tabInterval, cancelled: { token.isCancelled })
            DispatchQueue.main.async { [weak self, weak view] in
                guard let self, self.splitCancellation === token else { return }
                self.splitCancellation = nil
                defer { self.updateStatus() }
                guard let plan, let view, self.editors.indices.contains(self.current), self.editors[self.current] === view,
                      view.isEditable, !view.hasMarkedText(), view.multipleSelections == nil,
                      view.selectedRange() == selection, view.multiRevision?() == revision,
                      view.splitWidth == width, view.font == font, self.resolvedIndentation(for: view).width == tabs,
                      view.string.utf16.elementsEqual(snapshot.utf16) else { return }
                _ = view.applyMultiple(plan, beforeSelections: [.init(selection)], actionName: "拆分行")
            }
        }
    }
}
