import AppKit

extension App {
    func makeStatusRow() -> NSStackView {
        typingModeButton.target = self
        typingModeButton.bezelStyle = .inline
        typingModeButton.font = .monospacedSystemFont(ofSize: 11, weight: .medium)
        typingModeButton.widthAnchor.constraint(equalToConstant: 48).isActive = true
        typingModeButton.setAccessibilityLabel("切换插入和覆盖输入模式")
        status.lineBreakMode = .byTruncatingMiddle
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        status.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let row = NSStackView(views: [status, typingModeButton])
        row.orientation = .horizontal
        row.alignment = .centerY
        return row
    }

    @objc func toggleOverwrite(_ sender: Any?) {
        guard editors.indices.contains(current), let view = editors[current] as? SQLTextView,
              view.isEditable, !view.hasMarkedText(), view.composition == nil else { return }
        view.breakUndoCoalescing()
        view.overwriteMode.toggle()
        view.needsDisplay = true
        window.makeFirstResponder(view)
        updateStatus()
    }
}

extension SQLTextView {
    func overwriteTargets(for value: String, selections: [MultiSelection.Selection]) -> [MultiSelection.Selection] {
        let count = value.count
        let text = string as NSString
        return selections.enumerated().map { index, selection in
            // Keep explicit selections, virtual padding and partial tabs intact.
            guard selection.range.length == 0, selection.prefix == 0,
                  selection.columns?.isEmpty != false else { return selection }
            let start = selection.range.location
            let limit = index + 1 < selections.count ? selections[index + 1].range.location : text.length
            var end = start
            for _ in 0..<count {
                guard end < limit, ![10, 13, 0x2028, 0x2029].contains(text.character(at: end)) else { break }
                let cluster = text.rangeOfComposedCharacterSequence(at: end)
                guard cluster.location == end, NSMaxRange(cluster) <= limit else { break }
                end = NSMaxRange(cluster)
            }
            return .init(NSRange(location: start, length: end - start))
        }
    }
}
