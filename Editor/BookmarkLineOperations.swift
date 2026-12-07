import Foundation

enum BookmarkLineOperations {
    enum Operation {
        case copy, cut, removeMarked, removeUnmarked, paste(String)
        var mutates: Bool { if case .copy = self { return false }; return true }
        var touchesClipboard: Bool { switch self { case .copy, .cut, .paste: return true; default: return false } }
        var title: String { switch self { case .copy: return "复制书签行"; case .cut: return "剪切书签行"; case .removeMarked: return "删除书签行"; case .removeUnmarked: return "删除非书签行"; case .paste: return "粘贴到书签行" } }
    }
    struct Prepared {
        let plan: MultiSelection.Plan?
        let copiedText: String?
        let removedLines: Set<Int>
        let bookmarkLineUpdates: [Int: Int]
    }
    static func prepare(_ string: String, bookmarkedLines: Set<Int>, selection: NSRange, operation: Operation, cancellation: SearchCancellation = SearchCancellation(), maxInsertedUnits: Int = 32_000_000) throws -> Prepared {
        let text = string as NSString, metrics = TextMetrics(string)
        guard MultiSelection.normalize([.init(selection)], length: text.length) != nil else { throw ColumnEditor.Failure.invalid("选区已改变") }
        let marked = bookmarkedLines.filter { metrics.starts.indices.contains($0) }
        let copied = NSMutableString(capacity: min(text.length, 64_000))
        var ranges: [MultiSelection.Selection] = [], replacements: [String] = [], removed: Set<Int> = []
        if case .paste(let value) = operation, !marked.isEmpty, value.utf16.count > maxInsertedUnits / marked.count { throw ColumnEditor.Failure.tooLarge }
        for line in metrics.starts.indices {
            if line % 256 == 0 && cancellation.isCancelled { throw ColumnEditor.Failure.cancelled }
            let isMarked = marked.contains(line), start = metrics.starts[line], end = line + 1 < metrics.starts.count ? metrics.starts[line + 1] : text.length
            switch operation {
            case .copy, .cut:
                if isMarked { copied.append(text.substring(with: NSRange(location: start, length: end - start))) }
            default: break
            }
            if case .paste(let value) = operation {
                if isMarked {
                    var contentEnd = end
                    while contentEnd > start && (text.character(at: contentEnd - 1) == 10 || text.character(at: contentEnd - 1) == 13) { contentEnd -= 1 }
                    ranges.append(.init(NSRange(location: start, length: contentEnd - start))); replacements.append(value)
                }
            } else if operation.mutates {
                let deleting: Bool
                if case .removeUnmarked = operation { deleting = !isMarked } else { deleting = isMarked }
                if deleting {
                    removed.insert(line)
                    if let last = ranges.last, NSMaxRange(last.range) == start {
                        ranges[ranges.count - 1].range.length = end - last.range.location
                    } else { ranges.append(.init(NSRange(location: start, length: end - start))); replacements.append("") }
                }
            }
        }
        guard !cancellation.isCancelled else { throw ColumnEditor.Failure.cancelled }
        let clipboard: String?
        switch operation { case .copy, .cut: clipboard = copied as String; default: clipboard = nil }
        guard !ranges.isEmpty, let raw = MultiSelection.replacing(string, selections: ranges, values: replacements) else { return Prepared(plan: nil, copiedText: clipboard, removedLines: removed, bookmarkLineUpdates: [:]) }
        func mapped(_ point: Int, leftAffinity: Bool) -> Int {
            var delta = 0
            for change in raw.changes {
                if point < change.range.location || (leftAffinity && point == change.range.location) { break }
                if point < NSMaxRange(change.range) { return change.range.location + delta + min(point - change.range.location, change.replacement.utf16.count) }
                delta += change.replacement.utf16.count - change.range.length
            }
            return point + delta
        }
        let point = mapped(selection.location, leftAffinity: false)
        let plan = MultiSelection.Plan(range: raw.range, replacement: raw.replacement, selections: [.init(NSRange(location: point, length: 0))], changes: raw.changes, inverse: raw.inverse)
        var updates: [Int: Int] = [:]
        if case .paste = operation, !raw.changes.isEmpty {
            let after = TextMetrics(text.replacingCharacters(in: raw.range, with: raw.replacement))
            // Changes and marked line starts are ordered; map each marker to the first pasted line.
            var index = 0, delta = 0
            for line in marked.sorted() {
                let start = metrics.starts[line]
                while index < raw.changes.count && NSMaxRange(raw.changes[index].range) <= start && raw.changes[index].range.location < start {
                    delta += raw.changes[index].replacement.utf16.count - raw.changes[index].range.length; index += 1
                }
                updates[line] = after.lineNumber(at: start + delta) - 1
            }
        }
        guard !cancellation.isCancelled else { throw ColumnEditor.Failure.cancelled }
        return Prepared(plan: plan, copiedText: clipboard, removedLines: removed, bookmarkLineUpdates: updates)
    }
}
