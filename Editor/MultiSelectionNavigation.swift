import Foundation

extension MultiSelection {
    enum Movement { case left, right, up, down, wordLeft, wordRight, lineStart, lineEnd, documentStart, documentEnd }
    static func retargetColumns(_ string: String, selections: [Selection], tabWidth: Int, metrics supplied: TextMetrics? = nil) -> [Selection] {
        guard selections.contains(where: { $0.columns != nil }) else { return selections }
        let text = string as NSString, metrics = supplied?.length == (string as NSString).length ? supplied! : TextMetrics(string)
        return selections.map { selection in
            guard let columns = selection.columns, selection.range.location >= 0, selection.range.location <= text.length else { return selection }
            let line = metrics.lineNumber(at: selection.range.location) - 1
            let start = metrics.starts[line], end = line + 1 < metrics.starts.count ? metrics.starts[line + 1] : text.length
            var fresh = rectangle(text.substring(with: NSRange(location: start, length: end - start)), firstLine: 0, lastLine: 0, columns: columns, tabWidth: tabWidth)[0]
            fresh.range.location += start
            fresh.preferredColumn = selection.preferredColumn
            return fresh
        }
    }
    static func moving(_ string: String, selections: [Selection], movement: Movement, extend: Bool, tabWidth: Int, metrics supplied: TextMetrics? = nil, wordBoundary: ((Int, Bool) -> Int)? = nil) -> [Selection]? {
        let text = string as NSString, width = min(16, max(1, tabWidth))
        guard normalize(selections, length: text.length) != nil else { return nil }
        let metrics = supplied?.length == text.length ? supplied! : TextMetrics(string)
        func endOfLine(_ line: Int) -> Int {
            var end = line + 1 < metrics.starts.count ? metrics.starts[line + 1] : text.length
            while end > metrics.starts[line] && (text.character(at: end - 1) == 10 || text.character(at: end - 1) == 13) { end -= 1 }
            return end
        }
        func column(at position: Int) -> Int {
            let start = metrics.starts[metrics.lineNumber(at: position) - 1]
            return DisplayColumns.count(text.substring(with: NSRange(location: start, length: position - start)), tabWidth: width)
        }
        func columnCaret(_ column: Int, line: Int) -> Selection {
            let start = metrics.starts[line], end = endOfLine(line)
            var selection = rectangle(text.substring(with: NSRange(location: start, length: end - start)), firstLine: 0, lastLine: 0, columns: column..<column, tabWidth: width)[0]
            selection.range.location += start
            return selection
        }
        let moved = selections.map { selection -> Selection in
            let isCaret = selection.columns?.isEmpty ?? (selection.range.length == 0)
            let active = selection.head ?? (isCaret ? selection.range.location : NSMaxRange(selection.range))
            let line = metrics.lineNumber(at: active) - 1
            if !extend, let columns = selection.columns, movement == .left || movement == .right {
                let destination = columns.isEmpty ? max(0, columns.lowerBound + (movement == .left ? -1 : 1)) : (movement == .left ? columns.lowerBound : columns.upperBound)
                let target = columnCaret(destination, line: line)
                // A one-cell step must cross an indivisible double-width character.
                if columns.isEmpty && movement == .right && target.range == selection.range &&
                    target.range.length == 0 && target.prefix == 0 && active < endOfLine(line) {
                    return columnCaret(destination + 1, line: line)
                }
                if movement == .left && target.range.length == 0 && target.prefix == 0 {
                    let actual = column(at: target.range.location)
                    if actual < destination { return columnCaret(actual, line: line) }
                }
                return target
            }
            var position = active, preferred: Int?
            switch movement {
            case .left:
                if !extend && !isCaret { position = selection.range.location }
                else if selection.prefix > 0 && !extend { return Selection(selection.range, prefix: selection.prefix - 1) }
                else if active > 0 { position = text.rangeOfComposedCharacterSequence(at: active - 1).location }
            case .right:
                if !extend && !isCaret { position = NSMaxRange(selection.range) }
                else if selection.prefix > 0 && !extend { return Selection(selection.range, prefix: selection.prefix + 1) }
                else if active < text.length { position = NSMaxRange(text.rangeOfComposedCharacterSequence(at: active)) }
            case .wordLeft, .wordRight:
                if selection.prefix > 0 && movement == .wordLeft { position = selection.range.location }
                else { position = wordBoundary?(active, movement == .wordLeft) ?? active }
                if position == NSNotFound { position = movement == .wordLeft ? 0 : text.length }
            case .lineStart: position = metrics.starts[line]
            case .lineEnd: position = endOfLine(line)
            case .documentStart: position = 0
            case .documentEnd: position = text.length
            case .up, .down:
                let desired = selection.preferredColumn ?? selection.columns?.upperBound ?? (column(at: active) + selection.prefix)
                preferred = desired
                let next = min(metrics.starts.count - 1, max(0, line + (movement == .up ? -1 : 1)))
                let caret = columnCaret(desired, line: next)
                if !extend && (selection.columns != nil || selection.prefix > 0) {
                    var result = caret; result.preferredColumn = desired; return result
                }
                // Ordinary stream carets stop at the end of short lines and remember their goal column.
                position = caret.range.location
            }
            position = min(text.length, max(0, position))
            var result: Selection
            if extend {
                let anchor = selection.anchor ?? selection.range.location
                result = Selection(NSRange(location: min(anchor, position), length: abs(anchor - position)))
                result.anchor = anchor; result.head = position
            } else { result = Selection(NSRange(location: position, length: 0)) }
            result.preferredColumn = preferred
            return result
        }
        return normalize(moved, length: text.length)
    }
}
