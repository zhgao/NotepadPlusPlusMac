import Foundation

enum BlankOperations {
    enum Operation: Int, CaseIterable {
        case trimTrailing, trimLeading, trimBoth, eolToSpace, trimBothAndEOL
        case tabsToSpaces, spacesToTabs, leadingSpacesToTabs
        case removeEmptyLines, removeBlankLines
        var title: String {
            switch self {
            case .trimTrailing: return "清理行尾空白"
            case .trimLeading: return "清理行首空白"
            case .trimBoth: return "清理行首及行尾空白"
            case .eolToSpace: return "换行转为空格"
            case .trimBothAndEOL: return "清理两端空白并将换行转为空格"
            case .tabsToSpaces: return "制表符转为空格"
            case .spacesToTabs: return "空格转为制表符（全部）"
            case .leadingSpacesToTabs: return "空格转为制表符（仅行首）"
            case .removeEmptyLines: return "删除空行"
            case .removeBlankLines: return "删除空行（含空格和制表符）"
            }
        }
        var removesLines: Bool { self == .removeEmptyLines || self == .removeBlankLines }
    }
    private struct Change { let range: NSRange; let replacement: String }
    private struct Line { let start: Int; let contentEnd: Int; let end: Int }
    static func edit(_ string: String, selection: NSRange, operation: Operation, tabWidth: Int) -> LineOperations.Edit? {
        let text = string as NSString
        guard selection.location != NSNotFound, selection.location >= 0, selection.length >= 0,
              selection.location <= text.length, selection.length <= text.length - selection.location else { return nil }
        let width = min(16, max(1, tabWidth))
        let scope = selection.length == 0 || operation.removesLines ? NSRange(location: 0, length: text.length) : selection
        var lines: [Line] = [], position = 0, start = 0
        while position < text.length {
            let unit = text.character(at: position)
            if unit == 10 || unit == 13 {
                let end = position + (unit == 13 && position + 1 < text.length && text.character(at: position + 1) == 10 ? 2 : 1)
                lines.append(Line(start: start, contentEnd: position, end: end))
                start = end; position = end
            } else { position += 1 }
        }
        if start < text.length { lines.append(Line(start: start, contentEnd: text.length, end: text.length)) }
        let trimLeading = [.trimLeading, .trimBoth, .trimBothAndEOL].contains(operation)
        let trimTrailing = [.trimTrailing, .trimBoth, .trimBothAndEOL].contains(operation)
        var changes: [Change] = []
        func whitespace(_ offset: Int) -> Bool { let unit = text.character(at: offset); return unit == 32 || unit == 9 }
        for line in lines where line.end > scope.location && line.start < NSMaxRange(scope) {
            if operation.removesLines {
                let empty = line.start == line.contentEnd
                let blank = operation == .removeBlankLines && (line.start..<line.contentEnd).allSatisfy { whitespace($0) }
                if empty || blank { changes.append(Change(range: NSRange(location: line.start, length: line.end - line.start), replacement: "")) }
                continue
            }
            var leadingEnd = line.start
            if trimLeading {
                while leadingEnd < line.contentEnd && whitespace(leadingEnd) { leadingEnd += 1 }
                if leadingEnd > line.start { changes.append(Change(range: NSRange(location: line.start, length: leadingEnd - line.start), replacement: "")) }
            }
            if trimTrailing {
                var trailingStart = line.contentEnd
                while trailingStart > leadingEnd && whitespace(trailingStart - 1) { trailingStart -= 1 }
                if trailingStart < line.contentEnd { changes.append(Change(range: NSRange(location: trailingStart, length: line.contentEnd - trailingStart), replacement: "")) }
            }
            if operation == .eolToSpace || operation == .trimBothAndEOL {
                if line.end > line.contentEnd && line.contentEnd >= scope.location && line.end <= NSMaxRange(scope) {
                    changes.append(Change(range: NSRange(location: line.contentEnd, length: line.end - line.contentEnd), replacement: " "))
                }
            }
            guard operation == .tabsToSpaces || operation == .spacesToTabs || operation == .leadingSpacesToTabs else { continue }
            let body = text.substring(with: NSRange(location: line.start, length: line.contentEnd - line.start))
            var column = 0, offset = line.start, leading = true, runStart: Int?, runColumn = 0
            func finishSpaces() {
                guard let begin = runStart else { return }
                defer { runStart = nil }
                guard operation != .tabsToSpaces, operation != .leadingSpacesToTabs || leading else { return }
                let first = max(begin, scope.location), end = min(offset, NSMaxRange(scope))
                guard end > first else { return }
                var currentColumn = runColumn + first - begin, remaining = end - first, converted = ""
                while remaining > 0 {
                    let step = width - currentColumn % width
                    if remaining >= step { converted += "\t"; remaining -= step; currentColumn += step }
                    else { converted += String(repeating: " ", count: remaining); remaining = 0 }
                }
                let range = NSRange(location: first, length: end - first)
                if converted != text.substring(with: range) { changes.append(Change(range: range, replacement: converted)) }
            }
            for character in body {
                if character == " " {
                    if runStart == nil { runStart = offset; runColumn = column }
                    column += 1; offset += 1; continue
                }
                finishSpaces()
                let length = String(character).utf16.count
                if character == "\t" {
                    let count = width - column % width
                    if operation == .tabsToSpaces && offset >= scope.location && offset + length <= NSMaxRange(scope) {
                        changes.append(Change(range: NSRange(location: offset, length: length), replacement: String(repeating: " ", count: count)))
                    }
                    column += count
                } else { column += 1; leading = false }
                offset += length
            }
            finishSpaces()
        }
        guard !changes.isEmpty else { return nil }
        changes.sort { $0.range.location < $1.range.location }
        let range = NSRange(location: changes.first!.range.location, length: NSMaxRange(changes.last!.range) - changes.first!.range.location)
        let result = NSMutableString(string: text.substring(with: range))
        for change in changes.reversed() {
            result.replaceCharacters(in: NSRange(location: change.range.location - range.location, length: change.range.length), with: change.replacement)
        }
        func mapped(_ point: Int) -> Int {
            var delta = 0
            for change in changes {
                if point < change.range.location { break }
                let inserted = (change.replacement as NSString).length
                if point < NSMaxRange(change.range) { return change.range.location + delta + min(point - change.range.location, inserted) }
                delta += inserted - change.range.length
            }
            return point + delta
        }
        let selectionStart = mapped(selection.location), selectionEnd = mapped(NSMaxRange(selection))
        return LineOperations.Edit(range: range, replacement: result as String, selection: NSRange(location: selectionStart, length: selectionEnd - selectionStart))
    }
}
